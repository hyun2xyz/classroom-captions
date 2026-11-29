# 수업 자막 기술 비교와 검증 기록

## 0.7에서 다시 확인한 로컬 엔진

2026-11-29, Apple M2 Max 32 GB, macOS 26.4. 실제 설치된 0.6의 인식기는 2024년 9월 공개된 **Whisper large-v3-turbo 4-bit**(~442 MiB), 번역기는 2020년 공개된 **Meta M2M-100 418M int8**(~473 MiB)였습니다. 확인한 런타임은 MLX 0.32.5, mlx-whisper 0.4.3과 CTranslate2 4.9.1입니다. 자막이 뜨기까지는 발화가 쌓이는 시간, 모델 처리, 최종 확정을 위한 무음 감지가 각각 영향을 줍니다. 기존 방식은 발화 중 약 1.1초부터 누적된 오디오를 반복 인식합니다. [Whisper 모델 카드](https://github.com/openai/whisper/blob/main/model-card.md), [M2M-100 모델 카드](https://huggingface.co/facebook/m2m100_418M)

### 음성 인식 실측

한국어·일본어·영어별로 FLEURS 테스트 분할에서 길이 3~8초인 낭독 음성 10개씩, macOS 합성 수업 문장 5개씩을 사용했습니다. 세 모델에 동일한 45개 16 kHz 모노 파일을 입력했습니다. 한·일은 공백과 문장부호를 뺀 문자 오류율, 영어는 단어 오류율입니다. 숫자 표기 차이도 오류에 포함되어 있습니다. 시간은 모델 초기화 후 음성 인식만 걸린 시간으로, 자막 전체의 지연과 별개입니다. [FLEURS 자료](https://huggingface.co/datasets/google/fleurs), [FLEURS 논문](https://arxiv.org/abs/2205.12446)

| 인식기 | 처리 시간 중앙값 / 90백분위 | 실제 낭독 한 / 일 / 영 오류율 | 합성 수업 한 / 일 / 영 오류율 |
| --- | --- | --- | --- |
| 설치본 Whisper turbo 4-bit · MLX | 318 / 367 ms | 8.1% / 0.4% / 6.2% | 10.8% / 18.2% / 12.1% |
| Qwen3-ASR-0.6B 8-bit · MLX | 138 / 177 ms | 8.4% / 4.7% / 6.8% | 11.5% / 11.2% / 0.0% |
| Nemotron 3.5 Streaming 0.6B · Core ML 560 ms | 241 / 292 ms | 14.4% / 14.6% / 16.4% | 15.3% / 17.6% / 19.7% |

- **Qwen3-ASR**는 2026년 1월 공개된 Apache 2.0 가중치로 세 언어를 모두 지원합니다. 테스트한 0.6B 8-bit 변환은 Whisper보다 빨랐고 합성 일·영 개선을 확인했습니다. 같은 표본의 실제 사람 한·일 낭독 오류율은 Whisper가 낮았고, 변환 가중치는 약 964 MiB였습니다. 기존 인식기를 유지했습니다. [Qwen 공식 모델](https://huggingface.co/Qwen/Qwen3-ASR-0.6B), [MLX 변환](https://huggingface.co/mlx-community/Qwen3-ASR-0.6B-8bit)
- **Nemotron 3.5 Streaming**은 세 언어에서 상태를 이어받는 스트리밍 인식입니다. M2용 `encoder_v2`와 FluidAudio 0.18.5로 560 ms 프레임을 순서대로 전달했습니다. 번역을 거치기 전 첫 부분 텍스트가 나온 오디오 지점의 중앙값은 1.68초였고, Core ML 모델 로딩은 최초 약 22초, 캐시가 생긴 뒤 약 0.32초였습니다. 560 ms는 입력 블록 크기이며 첫 번역 자막 시간은 따로 측정해야 합니다. 세 언어 낭독의 오류율이 높아 시험 모델로만 확인했습니다. [NVIDIA 모델 카드와 OpenMDW-1.1](https://huggingface.co/nvidia/nemotron-3.5-asr-streaming-0.6b), [FluidAudio 구현](https://github.com/FluidInference/FluidAudio/blob/v0.18.5/Documentation/ASR/NemotronMultilingual.md)
- **Cohere Transcribe 2B**는 세 언어의 Apache 2.0 후보입니다. 공식 체크포인트는 Hugging Face 접근 동의가 필요해 자료 검토까지 진행했습니다. **Qwen Audio 3.1 ASR**은 공식 접속 안내에서 API를 확인했고, 이 Mac에서 설치할 수 있는 3.1 공개 체크포인트는 확인되지 않았습니다. [Cohere 모델 카드](https://huggingface.co/CohereLabs/cohere-transcribe-03-2026), [Qwen Audio 공식 3.1 자료](https://qwenaudio.github.io/qwen-audio-3.1-asr/)

### 텍스트 번역과 직접 음성 번역

- **Hy-MT2 1.8B 4-bit**는 2026년 5월 공개된 Apache 2.0 계열입니다. 한국어·일본어·영어 원문 각 5개를 두 목적 언어로 번역해 총 30건을 비교했습니다. 모델 초기화를 뺀 번역 시간 중앙값은 M2M-100 **429 ms**, Hy-MT2 **175 ms**였습니다. 영어 ‘body paragraph style’을 기존 엔진은 ‘시체 단락 스타일’로, 새 엔진은 ‘본문 단락 스타일’로 옮겼습니다. 한→일 문서 치수 및 일→한·영→일 내보내기 금지와 제출 시각을 별도로 확인했습니다. 수업의 내보내기 명령은 파일·버튼 등의 문맥이 함께 있을 때 용어 힌트를 사용합니다. [Tencent 공식 모델](https://huggingface.co/tencent/Hy-MT2-1.8B), [Apple Silicon용 4-bit 변환](https://huggingface.co/mlx-community/Hy-MT2-1.8B-4bit)
- 0.7의 **오프라인 · Hy-MT2**는 확정 자막을 GPU에서 번역합니다. 중간 자막은 M2M-100을 사용하며, Hy-MT2 로딩이나 결과 검증이 실패하면 M2M-100으로 이어갑니다. 별도 MLX-LM 환경과 약 985 MiB 가중치를 설치했으며, 기존 Whisper와 M2M-100 파일을 그대로 함께 사용합니다.
- **PLaMo 3 Translate 0.8B**는 2026년 11월 공개된 일본어 중심의 경량 후보입니다. 공식 페이지에 상업적 사용 등록 조건이 있어 자료 검토까지 진행했습니다. **TranslateGemma 4B**는 55개 언어 모델이며 접근 동의가 필요합니다. **Index-Translate**는 텍스트 번역 범위가 넓지만 Omni의 공개 음성 번역은 중↔영입니다. [PLaMo 3 모델과 조건](https://huggingface.co/pfnet/plamo-3-translate-0.8b), [TranslateGemma 모델 카드](https://huggingface.co/google/translategemma-4b-it), [Index-Translate 유지관리자 문서](https://github.com/bilibili/Index-Translate)
- **LFM3-Audio-2B**는 로컬 음성→번역 자막의 단일 모델 후보입니다. 세 언어가 음성 목록에 들어 있지만 공식 LiveASR 입력은 현재 영어이며, 직접 번역 성능은 영어를 포함한 방향 중심이라고 명시합니다. **Hibiki-Zero**는 유럽 언어 네 가지→영어, **Granite Speech 5.0**은 일본어를 지원하고 한국어는 해당 목록에 없습니다. 세 언어를 모두 실시간으로 처리할 모델을 선택할 때 이 범위가 중요합니다. [Liquid AI 모델 카드](https://huggingface.co/LiquidAI/LFM3-Audio-2B), [Kyutai Hibiki-Zero](https://github.com/kyutai-labs/hibiki-zero), [IBM Granite Speech 5.0](https://huggingface.co/blog/ibm-granite/granite-speech-5)

위 평가는 이 Mac의 고정된 소표본으로 진행했습니다. 실제 교실 소음과 여러 사람이 겹쳐 말하는 상황은 별도 검증이 필요합니다.

## 초기 한국어 → 일본어 프로토타입 조사

2026-11-29 · MacBook Pro M2 Max, 메모리 32 GB, macOS 26.4에서 조사했습니다. 한국어 단독 화자, 내장 또는 외장 마이크, 별도 일본어 음성 출력 없이 화면 자막으로 읽는 수업을 기준으로 삼았습니다.

## 구현 선택

마이크는 AVAudioEngine으로 받습니다. 앱에서 16 kHz 모노로 변환해, 사용자가 말을 이어가는 동안 현재까지 받은 발화를 주기적으로 인식하고 중간 일본어 자막을 표시합니다. 첫 중간 인식은 약 1.1초 분량의 음성에서 시작하며, 긴 발화는 약 1.2초 간격으로 갱신을 시도합니다. 무음이 약 280~480 ms 이어지거나 발화가 6.6초에 이르면 현재 구간을 다시 인식해 자막을 확정합니다. 계속 말해서 한도에 도달하면 끝부분 160 ms를 다음 구간에도 포함합니다.

오프라인 기본값은 **Whisper large-v3-turbo 4-bit · MLX → M2M-100 418M int8 · CTranslate2**입니다. Whisper에서 한국어를 인식하고, 한국어에서 일본어로 직접 번역하는 모델을 따로 실행합니다. Whisper의 일반 음성 번역 목적어는 영어이며, turbo 모델은 그 음성 번역 작업에도 권장되지 않습니다. [Whisper](https://github.com/openai/whisper), [MLX Whisper](https://github.com/ml-explore/mlx-examples/tree/main/whisper), [M2M-100 모델 카드](https://huggingface.co/facebook/m2m100_418M), [CTranslate2](https://github.com/OpenNMT/CTranslate2)

Google을 선택하면 음성 인식과 중간 자막은 계속 Mac에서 실행하고 완성된 한국어 텍스트만 해당 서비스에 보냅니다. 인터넷이나 API에 문제가 생기면 해당 자막부터 같은 로컬 모델로 처리합니다. [Gemini 텍스트 API](https://aistudio.google.com/api-reference/generate-content), [Cloud Translation Basic](https://docs.cloud.google.com/translate/docs/reference/rest/v2/translate)

## 방법별 비교

| 방법 | 이 수업에서의 장점 | 준비와 제약 |
| --- | --- | --- |
| MLX Whisper + M2M-100 | 네트워크 없이 로컬에서 한→일 직접 변환. 약 0.96 GB 모델로 두 작업을 단일 Mac에서 실행 | 고유명사와 조판 용어는 보정이 필요했습니다. 음성이 길면 구간을 나눕니다. [Whisper 양자화 파일](https://huggingface.co/mlx-community/whisper-large-v3-turbo-q4), [M2M-100 변환 파일](https://huggingface.co/VoragoStudios/gct-m2m100-418m-ct2) |
| whisper.cpp + 번역 엔진 | ARM NEON과 Metal을 지원하며 Swift 앱에 C/C++로 통합할 수 있습니다. MLX 대신 Python 없는 인식기로 옮길 때 적합합니다. | 공식 마이크 스트림은 간단한 예제입니다. 문장 확정, 재연결, 별도 한→일 번역 엔진이 필요합니다. [whisper.cpp](https://github.com/ggml-org/whisper.cpp), [마이크 스트림 예제](https://github.com/ggml-org/whisper.cpp/blob/master/examples/stream/README.md) |
| SimulStreaming / Whisper-Streaming | 결과를 얼마나 빨리 확정할지 제어하는 연구·참조 구현. 긴 끊김 없는 발표에서 활용 가능 | 원문의 동시 인식과 원하는 목적 언어 번역은 각각 확인해야 합니다. 일본어 자막의 모델 구성과 수정되는 중간 문장 표시가 추가 작업입니다. [Whisper-Streaming 논문](https://aclanthology.org/2023.ijcnlp-demo.3/), [SimulStreaming](https://github.com/ufal/SimulStreaming) |
| Argos Translate | 설치된 모델로 오프라인 번역. 가벼운 배포와 Python 연동 | 공식 패키지 색인에 한국어→일본어 직접 모델이 없었습니다. 한국어→영어→일본어의 두 번역을 거치면 수업 용어 손실 가능성이 더 큽니다. [Argos Translate](https://github.com/argosopentech/argos-translate), [공식 패키지 색인](https://github.com/argosopentech/argospm-index) |
| NLLB-200 distilled 600M | `kor_Hang`에서 `jpn_Jpan`으로 직접 번역하는 실험 후보 | 모델 카드의 CC-BY-NC 조건과 연구 용도 안내 때문에 유료 수업 기본 엔진으로 선택하지 않았습니다. [NLLB-200 모델 카드](https://huggingface.co/facebook/nllb-200-distilled-600M) |
| MADLAD-400 3B | Apache 2.0 다국어 번역 모델. 시험에서 문서 치수와 여러 고유명사를 보존했습니다. | 조사한 int8 변환 파일은 약 2.95 GB입니다. CPU에서 자막 한 구간에 1.33~2.70초가 걸렸고 일부 자막에 원문에 없는 동작이 추가됐습니다. [MADLAD 모델 카드](https://huggingface.co/google/madlad400-3b-mt), [int8 변환 파일](https://huggingface.co/Heng666/madlad400-3b-mt-ct2-int8/tree/main) |
| Tencent HY-MT1.5 1.8B | 한국어와 일본어 및 용어 지정 기능을 제공하는 로컬 번역 후보. MLX 4-bit 변환 약 1 GB | 배포 전 Hunyuan 모델 라이선스와 모델별 추론 시간을 확인해야 합니다. [공식 HY-MT](https://github.com/Tencent-Hunyuan/HY-MT), [MLX 변환 파일](https://huggingface.co/mlx-community/HY-MT1.5-1.8B-4bit) |
| Apple Speech + Translation | macOS와 별도 API 키 없이 통합 가능. 이 Mac에서 `ko-KR` 온디바이스 인식 지원을 확인했습니다. | 한→일 Translation 가용성은 `supported`로 조회되어 언어 다운로드가 필요합니다. 최신 SpeechAnalyzer는 별도 SDK로 검증해야 합니다. [SFSpeechRecognizer](https://developer.apple.com/documentation/speech/sfspeechrecognizer/supportsondevicerecognition), [SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/), [Translation](https://developer.apple.com/documentation/translation/translationsession) |
| 로컬 Whisper + Google Cloud Translation Basic | 한국어와 일본어 직접 지원. 짧은 원문을 일반 NMT로 번역 | 해당 API가 활성화된 프로젝트의 키가 필요합니다. 사용량은 프로젝트 과금 설정에 따릅니다. [언어](https://docs.cloud.google.com/translate/docs/languages), [인증](https://docs.cloud.google.com/translate/docs/authentication), [가격](https://cloud.google.com/translate/pricing) |
| 로컬 Whisper + Gemini 3.5 Flash-Lite | 고유명사, 숫자, 수업 문맥을 보존하도록 텍스트 번역을 지시할 수 있습니다. | 사용자가 입력한 Gemini API 키를 사용합니다. 키 권한, 지역, 사용 한도와 네트워크에 영향을 받습니다. [Gemini 3.5 Flash-Lite](https://aistudio.google.com/docs/models/gemini-3.5-flash-lite), [API 키](https://aistudio.google.com/docs/api-key) |
| Google Speech-to-Text V2 Chirp 3 + Cloud Translation | 한국어 스트리밍 인식에서 중간 결과를 받아 자막 지연을 더 줄일 수 있는 후보 | 원시 마이크 음성을 클라우드로 전송합니다. 인식 지역과 서비스 계정을 준비하고, 5분 스트리밍 상한에 맞춰 구간을 이어야 합니다. [Chirp 3](https://docs.cloud.google.com/speech-to-text/docs/models/chirp-3), [인식 할당량과 제한](https://docs.cloud.google.com/speech-to-text/docs/quotas) |
| Gemini 3.5 Live Translate | 실시간 음성 통역과 일본어 음성 출력이 필요할 때 고려할 미리보기 모델 | 상시 스트리밍 연결에서 마이크 데이터를 보냅니다. 이 수업의 텍스트 자막 용도로는 로컬 음성 인식과 텍스트 번역만으로 요구를 충족할 수 있습니다. [Gemini Live Translate](https://aistudio.google.com/docs/models/gemini-3.5-live-translate-preview) |

## 이 Mac에서 확인한 범위

- 공개 모델 파일을 고정 리비전에서 가져와 SHA-256으로 확인한 뒤 설치했습니다. 모델 설치 후에는 다운로드 없이 실행합니다.
- macOS 한국어 음성으로 만든 세 수업 문장을 앱에 실시간 속도로 넣었습니다. 외부 네트워크 연결을 차단한 상태에서 22.05 kHz 원본이 16 kHz로 변환되고, 발화 분할부터 MLX 인식, 일본어 번역, 앱 자막 처리까지 연결됐습니다.
- 세 발화의 인식과 번역에 각각 약 0.77초, 0.86초, 1.21초가 걸렸습니다. 발화 구간이 확정된 뒤부터의 모델 처리 시간이며, 발화 중 기다리는 시간과 마지막 무음 감지 시간은 별도입니다.
- 0.4에서는 네트워크를 차단한 채 연속 수업 예문을 실제 재생 속도로 입력했습니다. 첫 중간 자막은 입력 시작 1.646초 뒤에 표시됐습니다. 첫 발화의 중간 자막 5개가 나온 뒤 8.065초에 같은 발화의 최종 자막을 확인했습니다. 이 시간은 합성 음원 시험에 해당합니다.
- 첫 번째 시도에서 `인디자인 → インデックス`, `단락 → 탈락`, `글줄 간격 → 文字間隔`이 관찰됐습니다. 수업 용어를 Whisper에 힌트로 주고 제품명을 보존하도록 수정했습니다. 짧은 문장 모음에서의 확인이므로 실제 교실 발화, 소음, 발음에 따라 정확도가 달라질 수 있습니다.
- 초기 유리 오버레이에서 일본어 문장, 마이크 상태, 시작·중지 동작을 확인했습니다. Google 요청 형식과 HTTP 429에서 오프라인으로 전환하는 동작은 모의 응답으로 검증했습니다.

## 번역 엔진 추가 실측

같은 한국어 수업 문장 7개를 각 번역 엔진에 입력했습니다. 표의 시간은 모델 로딩과 음성 인식을 제외한 문장별 번역 시간이며, 문장 수가 적어 일반 정확도 순위를 뜻하지 않습니다.

| 번역 엔진 | 이 Mac에서의 시간 | 관찰 |
| --- | --- | --- |
| Argos 1.1 한국어 → 영어 → 일본어 | 0.11~0.27초 | ‘단락 스타일’을 전기 단락으로 해석했습니다. 제출 시각 문장에서는 원문에 없는 날짜와 문자열이 나왔습니다. [공식 패키지 색인](https://github.com/argosopentech/argospm-index) |
| M2M-100 418M 직접 한→일 | 0.31~0.69초 | 사용한 제품명과 제출 시각을 보존했습니다. 문서 치수를 `倍数`로 옮긴 사례는 번역 입력을 `210 mm × 297 mm`로 정규화해 개선했습니다. [M2M-100 모델 카드](https://huggingface.co/facebook/m2m100_418M) |
| MADLAD-400 3B int8 변환, CPU | 1.33~2.70초 | 문서 치수는 정확히 옮겼지만 ‘내보내기’에 별도의 ‘저장 클릭’ 단계를 덧붙였습니다. 같은 변환 파일을 CTranslate2 4.9.1의 실험적 MPS 설정으로 실행하면 7개 모두 미인식 토큰이 반복됐습니다. [변환 파일](https://huggingface.co/Heng666/madlad400-3b-mt-ct2-int8), [CTranslate2 양자화 문서](https://opennmt.net/CTranslate2/quantization.html) |
