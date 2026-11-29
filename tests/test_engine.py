import base64
import unittest
from http.client import IncompleteRead
from threading import Event
from unittest.mock import Mock, patch
from urllib.error import HTTPError

import numpy as np

from engine import captions


class TranslationTests(unittest.TestCase):
    def google_engine(self, provider="gemini"):
        engine = captions.CaptionEngine.__new__(captions.CaptionEngine)
        engine.np = np
        engine.provider, engine.key = provider, "test-key"
        engine.source_language, engine.target_language = "ko", "ja"
        engine.hy, engine.local_fallback = None, False
        engine.translation = Mock(translate=Mock(return_value="授業を始めます。"))
        return engine

    @staticmethod
    def speech_audio():
        samples = np.tile(np.repeat(np.array([18, 100, 71, 115, 32], dtype="<i2"), 320), 4)
        return base64.b64encode(samples.tobytes()).decode()

    def test_background_without_speech_is_not_transcribed(self):
        engine = self.google_engine("offline")
        engine.transcribe = Mock()
        noise = np.random.default_rng(42).normal(0, 90, size=16_000).astype("<i2")
        audio = base64.b64encode(noise.tobytes()).decode()
        for final in (False, True):
            result = engine.caption(audio, is_final=final)
            self.assertEqual(result["source"], "")
            self.assertEqual(result["translation"], "")
        engine.transcribe.assert_not_called()

    def test_design_names_and_recognition_confusion(self):
        text = "인디자인에서 본문 탈락 스타일을 만들고 애프터 이펙트에서 출력합니다."
        self.assertEqual(captions.normalize_terms(text),
                         "InDesign에서 본문 단락 스타일을 만들고 After Effects에서 출력합니다.")
        self.assertEqual(captions.normalize_terms("신청이 탈락했어요."), "신청이 탈락했어요.")

    def test_normalize_only_dimensions_with_explicit_units(self):
        self.assertEqual(captions.normalize_dimensions("크기는 210mm 곱하기 297mm입니다."),
                         "크기는 210 mm × 297 mm입니다.")
        self.assertEqual(captions.normalize_dimensions("12.5 밀리미터 x 3 mm"), "12.5 mm × 3 mm")
        self.assertEqual(captions.normalize_dimensions("2 곱하기 3은 6입니다."), "2 곱하기 3은 6입니다.")
        engine = self.google_engine("offline")
        engine.translate("210mm 곱하기 297mm")
        engine.translation.translate.assert_called_once_with("210 mm × 297 mm", "ko", "ja")

    @patch.object(captions, "google_request")
    def test_gemini_receives_text_and_returns_visible_parts(self, request):
        request.return_value = {"candidates": [{"content": {"parts": [
            {"text": "hidden", "thought": True}, {"text": "授業を始めます。"}
        ]}}]}
        self.assertEqual(captions.google_translate("수업을 시작합니다.", "test-key", "gemini", "ko", "ja"),
                         "授業を始めます。")
        _, _, payload = request.call_args.args
        self.assertEqual(payload["contents"][0]["parts"], [{"text": "수업을 시작합니다."}])

    @patch.object(captions, "google_request")
    def test_cloud_translation_uses_selected_direction(self, request):
        request.return_value = {"data": {"translations": [{"translatedText": "PDF &amp; 画像"}]}}
        self.assertEqual(captions.google_translate("PDF and images", "test-key", "google-cloud", "en", "ja"), "PDF & 画像")
        self.assertEqual(request.call_args.args[2]["source"], "en")
        self.assertEqual(request.call_args.args[2]["target"], "ja")

    @patch.object(captions, "google_translate")
    def test_only_finished_recognition_is_sent_to_google(self, translate):
        translate.return_value = "授業を始めます。"
        engine = self.google_engine()
        engine.transcribe = Mock(return_value="수업을 시작합니다.")
        audio = self.speech_audio()
        preview = engine.caption(audio, is_final=False)
        self.assertEqual(preview["translation"], "授業を始めます。")
        self.assertEqual(preview["provider"], "offline")
        self.assertTrue(engine.transcribe.call_args.kwargs["preview"])
        translate.assert_not_called()
        final = engine.caption(audio, is_final=True)
        self.assertEqual(final["provider"], "gemini")
        self.assertFalse(engine.transcribe.call_args.kwargs["preview"])
        translate.assert_called_once_with("수업을 시작합니다.", "test-key", "gemini", "ko", "ja")

    def test_preview_with_incomplete_dimension_waits_for_second_measurement(self):
        engine = self.google_engine("offline")
        engine.transcribe = Mock(return_value="문서 크기는 210mm 곱하기")
        audio = self.speech_audio()
        result = engine.caption(audio, is_final=False)
        self.assertEqual(result["translation"], "")
        engine.translation.translate.assert_not_called()

    def test_hy_mt2_is_used_for_final_captions_and_falls_back_on_failure(self):
        engine = self.google_engine("offline")
        engine.transcribe = Mock(return_value="수업을 시작합니다.")
        hy = Mock(translate=Mock(side_effect=["授業を始めましょう。", RuntimeError("model unavailable")]))
        engine.hy = hy
        audio = self.speech_audio()

        preview = engine.caption(audio, is_final=False)
        self.assertEqual(preview["translation_model"], "m2m100")
        hy.translate.assert_not_called()

        final = engine.caption(audio)
        self.assertEqual(final["translation"], "授業を始めましょう。")
        self.assertEqual(final["translation_model"], "hy-mt2")

        fallback = engine.caption(audio)
        self.assertEqual(fallback["translation"], "授業を始めます。")
        self.assertEqual(fallback["translation_model"], "m2m100")
        self.assertTrue(fallback["local_fallback"])
        self.assertIsNone(engine.hy)

    @patch.object(captions, "google_translate")
    def test_google_failure_translates_same_segment_offline_and_stays_offline(self, translate):
        for failure in (HTTPError("https://example.invalid", 401, "", {}, None),
                        HTTPError("https://example.invalid", 429, "", {}, None),
                        IncompleteRead(b"{", 10), TimeoutError()):
            with self.subTest(error=failure):
                translate.reset_mock()
                translate.side_effect = failure
                engine = self.google_engine()
                self.assertEqual(engine.translate("수업을 시작합니다."), ("授業を始めます。", True))
                self.assertEqual(engine.translate("다음 문장"), ("授業を始めます。", False))
                self.assertIsNone(engine.key)
                self.assertEqual(translate.call_count, 1)

    @patch.object(captions, "google_request")
    def test_google_malformed_response_falls_back(self, request):
        cases = (("gemini", {"candidates": None}),
                 ("gemini", {"candidates": [{"content": {"parts": None}}]}),
                 ("google-cloud", {"data": {"translations": [{"translatedText": None}]}}))
        for provider, payload in cases:
            with self.subTest(provider=provider, payload=payload):
                request.return_value = payload
                engine = self.google_engine(provider)
                self.assertEqual(engine.translate("수업을 시작합니다."), ("授業を始めます。", True))
                self.assertEqual(engine.provider, "offline")

    @patch.object(captions, "google_translate")
    def test_wall_deadline_does_not_wait_for_late_success(self, translate):
        release = Event()
        finished = Event()

        def slow_request(*args):
            release.wait(2)
            finished.set()
            return "遅れた翻訳。"

        translate.side_effect = slow_request
        engine = self.google_engine()
        engine.google_deadline = 0.02
        try:
            self.assertEqual(engine.translate("수업을 시작합니다."), ("授業を始めます。", True))
            self.assertFalse(finished.is_set())
        finally:
            release.set()
            self.assertTrue(finished.wait(1))
        self.assertEqual(engine.translate("다음 문장"), ("授業を始めます。", False))
        self.assertEqual(translate.call_count, 1)


if __name__ == "__main__":
    unittest.main()
