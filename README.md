<p align="center">
  <img src="Assets/AppIcon.png" alt="흰 바탕에 검은 손글씨로 쓴 ‘한’" width="128" height="128">
</p>

<h1 align="center">한/영 · han young</h1>

<p align="center"><strong>Mac에서 실행하는 로컬 실시간 번역기</strong></p>

마이크나 선택한 앱에서 들리는 말을 번역해 화면 위에 자막으로 띄웁니다. 한국어·영어·일본어 사이의 여섯 번역 방향을 지원합니다. 기본 엔진은 설치 후 오프라인으로 작동합니다.

[설치](#설치) · [첫 실행](#첫-실행) · [English](#english) · [日本語](#日本語) · [최신 릴리스](https://github.com/hyun2xyz/classroom-captions/releases/latest)

## 설치

**Apple Silicon Mac · macOS 15 이상**이 필요합니다. 처음 설치할 때는 인터넷에 연결하고 macOS 15 이상 SDK가 포함된 Xcode 또는 Command Line Tools를 준비합니다. 설치 스크립트가 Python 환경과 기본 모델 파일 약 0.96 GB를 준비하고 `~/Applications/han young.app`에 앱을 설치합니다.

### Codex 또는 Claude Code로 설치

이 Mac에서 실행 중인 Codex나 Claude Code에 아래 요청을 복사해 붙여 넣으세요.

```text
https://github.com/hyun2xyz/classroom-captions 저장소의 한/영(han young)을 이 Mac에 설치해 주세요. 저장소의 AGENTS.md를 읽고 ./scripts/install.sh를 실행한 뒤, ~/Applications/han young.app을 열어 주세요.
```

### 터미널에서 설치

```sh
git clone --depth 1 https://github.com/hyun2xyz/classroom-captions.git
cd classroom-captions
./scripts/install.sh
open "$HOME/Applications/han young.app"
```

개발 도구가 없으면 `xcode-select --install`을 실행하고 macOS 설치 창에서 완료한 뒤 설치 스크립트를 다시 실행하세요. 선택형 번역 모델 Hy-MT2도 설치하려면 `./scripts/install.sh --hy-mt2`를 실행하세요. 모델 파일 약 1.03 GB와 별도 런타임이 추가됩니다.

이미 설치했다면 앱을 종료한 뒤 저장소를 업데이트하고 `./scripts/install.sh`를 다시 실행하세요.

## 첫 실행

1. **앱 언어**에서 한국어, English, 日本語 중 하나를 고릅니다. 선택하면 설정 창이 열립니다.
2. **번역 방향**에서 왼쪽에 말하는 언어, 오른쪽에 읽을 자막 언어를 고릅니다. 기본 방향은 한국어 → 일본어입니다.
3. **오디오 입력**에서 시스템 기본 마이크 또는 소리를 재생할 앱을 고릅니다.
4. 메뉴 막대의 말풍선 아이콘을 누르거나 자막 창을 우클릭한 뒤 **마이크 켜기** 또는 **앱 소리 켜기**를 선택합니다. macOS에서 권한 안내가 나타나면 안내에 따라 선택한 오디오 입력을 허용합니다.
5. **듣는 중**이 표시되면 말하거나 선택한 앱에서 음성을 재생하세요. 말하는 동안 중간 자막이 갱신되고, 잠깐 쉬면 확정 자막이 표시됩니다. 같은 메뉴에서 듣기를 끌 수 있습니다.

## 자막 창과 기록

- **위치와 화면**은 자막 글자 영역을 드래그해 옮깁니다. **설정 → 위치 초기화**로 오른쪽 위에 되돌릴 수 있습니다. 디스플레이가 여러 대라면 메뉴의 **자막 화면**에서 선택하세요. 온라인으로 자막을 보여 줄 때는 자막이 놓인 전체 디스플레이를 공유합니다.
- **글자와 배경**은 메뉴의 **큰 자막**으로 빠르게 확대하거나 **설정**에서 글꼴, 크기, 행간, 정렬, 배경과 표시 개수를 조절합니다. 기본 표시 방식은 **텍스트만**이고, **배경**은 글줄 길이에 맞춰 색을 입힙니다. 색상 견본 옆 **↺**로 기본 흰색을 복원합니다. 최근 자막을 1~8개 표시할 수 있고 긴 자막은 창 위에서 스크롤해 읽을 수 있습니다.
- **설정**은 메뉴 막대, 자막 창의 우클릭 메뉴, Dock 아이콘에서 다시 열 수 있습니다. 앱 언어와 번역 방향을 각각 바꿀 수 있습니다.
- **자막 기록**은 앱이 실행되는 동안 최근 확정 자막을 최대 200개 보관합니다. 메뉴의 **자막 기록**에서 내용을 읽고, 복사하거나 텍스트 파일로 저장할 수 있습니다.

## 번역 엔진과 개인정보

오디오 입력을 끈 상태에서 메뉴 막대의 **번역 엔진**을 엽니다.

- **오프라인 · M2M-100**은 기본 엔진입니다. 음성 인식, 중간 자막과 확정 자막이 모두 Mac에서 처리됩니다. 설치를 마치면 인터넷 연결이나 API 키 없이 쓸 수 있습니다.
- **오프라인 · Hy-MT2**는 선택 설치한 경우 표시됩니다. 중간 자막은 M2M-100으로 번역하고 확정 자막은 Hy-MT2로 번역합니다. 처음 켜면 모델을 준비하는 데 시간이 걸릴 수 있습니다. Hy-MT2에 문제가 생기면 M2M-100으로 이어갑니다.
- **Gemini API 키 연결** 또는 **Cloud Translation 키 연결**을 선택해 Google의 텍스트 번역을 쓸 수 있습니다. 키는 Mac 키체인에 저장되고, API 사용량은 사용자의 Google 계정 또는 프로젝트에 집계됩니다.

원본 오디오는 Mac의 메모리에서 처리합니다. Google을 연결한 경우에도 음성 인식과 중간 자막은 Mac에서 처리하고, 확정된 원문 텍스트만 번역을 위해 Google로 보냅니다. 연결에 실패하거나 5초 안에 응답을 받지 못하면 해당 문장부터 오프라인으로 번역합니다. Google을 다시 쓰려면 **번역 엔진**에서 연결을 선택하세요. 앱을 새로 열면 오프라인으로 시작합니다.

### 사용 모델

로컬 모델의 라이선스는 원본 기준입니다. 설치 스크립트는 공개 변환 파일을 지정한 리비전에서 내려받아 SHA-256을 확인합니다.

| 모델 | 공개 기록 | 앱에서 하는 일 |
| --- | --- | --- |
| [OpenAI Whisper large-v3-turbo](https://github.com/openai/whisper#license) · MIT | [2024-09-30 패키지](https://github.com/openai/whisper/releases/tag/v20240930) · [2024-10-01 모델 발표](https://github.com/openai/whisper/discussions/2363) | 한국어·영어·일본어 음성을 같은 언어의 텍스트로 인식합니다. 모든 번역 모드에서 MLX 4비트로 실행합니다. [Whisper 설치 파일](https://huggingface.co/mlx-community/whisper-large-v3-turbo-q4/tree/660c343bbf4e52ac257f0b7d952e5388e6f93bef) |
| [Meta M2M-100 418M](https://huggingface.co/facebook/m2m100_418M) · MIT | [2020-10-21 논문](https://arxiv.org/abs/2010.11125) | 중간 자막과 기본 확정 자막을 번역합니다. CTranslate2 8비트로 실행합니다. [M2M-100 설치 파일](https://huggingface.co/VoragoStudios/gct-m2m100-418m-ct2/tree/09bd1aceee8a638b4e102bded4dfb8dbf20af4bd) |
| [Tencent Hy-MT2 1.8B](https://huggingface.co/tencent/Hy-MT2-1.8B) · Apache 2.0 | [2026-05-21 공개](https://github.com/Tencent-Hunyuan/Hy-MT2#news) | 선택형 확정 자막을 번역합니다. MLX 4비트로 실행합니다. [Hy-MT2 설치 파일](https://huggingface.co/mlx-community/Hy-MT2-1.8B-4bit/tree/e5c6fe56c7b3bc77fae5ae92db31f2178f1e6912) |
| [Google Gemini 3.5 Flash-Lite](https://aistudio.google.com/docs/models/gemini-3.5-flash-lite) · API | [2026-07-21 정식 공개](https://aistudio.google.com/docs/changelog#07-21-2026) | 연결한 키로 확정 자막을 번역합니다. 이름, 숫자, 명령과 기술 용어를 보존하도록 모델에 요청합니다. |
| [Google Cloud Translation Basic v2](https://docs.cloud.google.com/translate/docs/reference/rest/v2/translate) · API | [2016-11-15 NMT 도입 발표](https://blog.google/products-and-platforms/products/translate/found-translation-more-accurate-fluent-sentences-google-translate/) · [2017-04-06 API 정식 제공](https://docs.cloud.google.com/translate/docs/release-notes#April_06_2017) | 별도 Google Cloud 키로 확정 자막을 번역합니다. Google이 관리하는 기본 NMT 서비스를 호출합니다. |

## English

**han young** is a local live translator for Mac. It turns speech from your microphone or a selected app into captions in Korean, English, or Japanese. You need an Apple Silicon Mac with macOS 15 or later and Xcode or Command Line Tools with the macOS 15 SDK or later.

Follow the [Terminal installation commands](#터미널에서-설치), then open `~/Applications/han young.app` and choose **English**. In **Settings**, choose the translation direction and audio input. From the menu bar, select **Start microphone** or **Start app audio** and follow the macOS permission prompts. The default engine works offline after setup.

## 日本語

**han young（한/영）** は Mac で動くローカルのリアルタイム翻訳アプリです。マイクまたは選んだアプリの音声を、韓国語・英語・日本語の字幕に翻訳します。Apple Silicon 搭載の Mac、macOS 15 以降、macOS 15 以降の SDK を含む Xcode または Command Line Tools が必要です。

[ターミナルでのインストール手順](#터미널에서-설치)を実行し、`~/Applications/han young.app` を開いて **日本語**を選びます。**設定**で翻訳方向と音声入力を選び、メニューバーの **マイクを開始** または **アプリ音声を開始** を押して、macOS の案内に従って音声入力を許可します。初期設定後、標準の翻訳エンジンはオフラインで動作します。

## 개발과 확인

설치 후 `./scripts/build-app.sh`로 `.build`에 앱을 빌드할 수 있습니다. `./scripts/check.sh`는 `ffmpeg`와 macOS의 한국어 음성 `Yuna`, 일본어 음성 `Kyoko`를 사용합니다.

```sh
./scripts/build-app.sh
./scripts/check.sh
./scripts/check.sh --hy-mt2  # Hy-MT2를 설치했을 때 실행
```

[기술 비교와 검증 기록](RESEARCH.md)
