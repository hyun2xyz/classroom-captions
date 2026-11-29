# 수업 자막

Mac 마이크나 앱 소리를 듣고, 말하는 도중에 번역 자막을 화면 오른쪽 위에 띄웁니다. 기본 번역 방향은 한국어 → 일본어이며, 기본 엔진은 Apple Silicon에서 오프라인으로 실행됩니다.

## 설치

**Apple Silicon Mac · macOS 15 이상**에서 실행됩니다. 처음 설치할 때 인터넷 연결과 macOS 15 이상 SDK가 포함된 Xcode Command Line Tools가 필요합니다. 설치 스크립트가 Python 환경과 모델 파일을 준비하고 `~/Applications/수업 자막.app`을 만듭니다. 기본 오프라인 모델 파일은 약 0.96 GB입니다.

Codex나 Claude Code를 사용하는 경우, Mac 로컬 세션에 아래 문장을 붙여 넣으세요.

```text
https://github.com/hyun2xyz/classroom-captions 이 레포의 수업 자막 앱을 이 Mac에 설치해 주세요.
```

터미널에서 직접 설치할 수도 있습니다.

```sh
git clone --depth 1 https://github.com/hyun2xyz/classroom-captions.git
cd classroom-captions
./scripts/install.sh
open "$HOME/Applications/수업 자막.app"
```

개발 도구가 없으면 `xcode-select --install`을 실행하고 Apple 설치 창에서 완료한 뒤 다시 시도하세요. 선택형 Hy-MT2도 설치하려면 `./scripts/install.sh --hy-mt2`를 사용하세요. 모델 파일 약 1.03 GB와 별도 런타임이 추가됩니다.

**English / 日本語** · On an Apple Silicon Mac with macOS 15 or later, clone this repository and run `./scripts/install.sh`. Choose English or 日本語 on the first app launch. Apple Silicon 搭載の Mac（macOS 15 以降）で上のコマンドを実行し、初回起動時に日本語を選べます。

## 수업에서 쓰기

1. `~/Applications/수업 자막.app`을 엽니다. 첫 실행에는 한국어·English·日本語 중 앱 언어를 고르고, 열리는 설정에서 입력 언어와 자막 언어를 확인합니다.
2. 자막을 우클릭하거나 메뉴 막대의 자막 아이콘을 눌러 **마이크 켜기**를 선택합니다. macOS가 처음 권한을 묻는 경우 허용합니다. 권한을 거부했다면 **마이크 설정 열기**를 누릅니다.
3. **듣는 중**이 표시되면 선택한 입력 언어로 말합니다. **중간 자막**은 말하는 도중에 갱신되고, 잠깐 쉬면 앱이 발화 전체를 읽어 최종 자막을 표시합니다. 같은 메뉴의 **마이크 끄기**로 입력을 멈춥니다.
4. 프로젝터처럼 별도의 화면에는 메뉴 막대에서 **자막 화면**을 선택합니다. **큰 자막**으로 글자를 키울 수 있습니다. 문장이 화면보다 길면 자막 위에서 스크롤해 끝까지 읽을 수 있습니다. 온라인으로 보여 줄 때는 자막이 놓인 전체 디스플레이를 공유합니다.

## 자막 창 설정

- **위치**는 자막 글자 영역을 잡아 드래그하면 옮길 수 있습니다. 위치는 기억되며 **설정 → 위치 초기화**로 오른쪽 위에 되돌릴 수 있습니다.
- **모양**은 메뉴 막대의 자막 아이콘이나 자막 창의 우클릭 메뉴에서 **설정**을 열어 바꿉니다. **텍스트만**이 기본 표시 방식이며, **배경**에서는 글줄 길이에 맞춰 색을 넣습니다. 색상 견본 옆의 **↺**를 누르면 흰색으로 돌아갑니다. 듣기를 멈춘 상태에서는 표시 개수만큼 예시를 보여주고, 듣는 중에는 실제 자막을 보여줍니다.
- **정렬**은 왼쪽·가운데·오른쪽 중에서 고릅니다. 영어와 한국어는 단어 사이와 원문에 있던 하이픈을 줄바꿈 경계로 쓰며, 일본어는 일본어 조판 규칙을 적용합니다. 한 단어가 자막 폭보다 길면 화면에 맞춰 이어 표시합니다. 숫자 입력과 위아래 버튼으로 글자 크기·행간·배경 불투명도를 조절할 수 있으며, 실시간 **자막 표시 개수**는 최근 1~8개입니다.
- **앱 언어**는 설정에서 언제든 바꿀 수 있습니다. 번역 방향에는 별도의 선택이 적용됩니다.
- **번역 방향**에서 왼쪽은 입력 언어, 오른쪽은 자막 언어를 고릅니다. 반대쪽에 이미 있는 언어를 고르면 두 언어의 자리를 바꿉니다. 자막이 켜진 상태에서 방향을 바꾸면 새 언어로 듣기를 다시 시작합니다.
- 앱을 실행하면 Dock과 macOS 앱 전환기(`⌘ Tab`)에 표시됩니다. Dock 아이콘을 다시 누르면 설정이 열립니다.
- **기록**은 현재 실행 동안 확정 자막을 최근 200개까지 보관합니다. **자막 기록**에서 내용을 읽거나 복사하고 텍스트 파일로 직접 저장할 수 있습니다. 원본 오디오는 저장하지 않습니다.
- **오디오 입력**에서 시스템 기본 마이크 또는 실행 중인 앱을 선택합니다. 앱을 고르면 좌우 재생 채널을 받아 음성 인식용 모노로 섞습니다. 처음 사용할 때 macOS가 시스템 오디오 녹음 권한을 요청합니다. 자막이 켜진 상태에서 입력을 바꾸면 선택한 입력으로 다시 시작합니다. [Apple Core Audio 앱 소리 캡처](https://developer.apple.com/documentation/CoreAudio/capturing-system-audio-with-core-audio-taps)

## 번역 엔진 선택

마이크나 앱 소리를 끈 상태에서 메뉴 막대의 자막 아이콘을 눌러 **번역 엔진**을 엽니다. 기본 오프라인 번역은 **M2M-100**입니다. **오프라인 · Hy-MT2**를 고르면 중간 자막은 기존 방식으로 표시하고, 확정 자막은 로컬 Hy-MT2로 번역합니다. Hy-MT2를 불러오지 못하면 M2M-100으로 전환합니다. 두 옵션 모두 키 없이 사용할 수 있습니다.

Google을 사용하려면 **Gemini API 키 연결** 또는 **Cloud Translation 키 연결**에서 본인의 키를 입력합니다. 키는 Mac 키체인에 저장되며, 사용량은 각 Google 계정과 프로젝트에 귀속됩니다.

Google 모드에서도 음성 인식과 중간 자막은 Mac에서 처리합니다. 확정된 인식 문장만 Google에 전달합니다. 응답이 5초를 넘기거나 연결에 실패하면 해당 문장부터 오프라인으로 번역합니다. 이후에도 오프라인을 유지하고, Google을 다시 쓰려면 **번역 엔진**에서 연결을 선택합니다. 앱을 열 때 기본 엔진은 오프라인입니다.

### 사용 모델

앱에서는 한국어 ↔ 일본어, 한국어 ↔ 영어, 일본어 ↔ 영어 총 여섯 방향을 지원합니다. 아래 로컬 모델의 날짜와 라이선스는 원본 모델 기준입니다. 설치 시 공개 변환 파일을 고정 리비전에서 내려받아 SHA-256을 확인합니다.

| 모델 | 공개일 | 앱에서 하는 일 |
| --- | --- | --- |
| OpenAI Whisper large-v3-turbo · MIT | 2024-09-30 패키지 공개 | 한국어·일본어·영어 음성을 같은 언어의 텍스트로 인식합니다. 모든 엔진에서 MLX 4비트로 실행합니다. [패키지 릴리스](https://github.com/openai/whisper/releases/tag/v20240930) · [10월 1일 모델 발표](https://github.com/openai/whisper/discussions/2363) · [설치 가중치](https://huggingface.co/mlx-community/whisper-large-v3-turbo-q4) |
| Meta M2M-100 418M · MIT | 2020-10-21 논문 공개 | 중간 자막과 기본 확정 자막을 번역합니다. 원본은 100개 언어 간 직접 번역을 지원하며 앱은 CTranslate2 8비트를 사용합니다. [공개 논문](https://arxiv.org/abs/2010.11125) · [모델 카드](https://huggingface.co/facebook/m2m100_418M) · [설치 가중치](https://huggingface.co/VoragoStudios/gct-m2m100-418m-ct2) |
| Tencent Hy-MT2 1.8B · Apache 2.0 | 2026-05-21 | 선택형 확정 자막 번역입니다. 원본은 33개 언어를 지원하며 앱은 MLX 4비트를 사용합니다. 실패하면 M2M-100으로 이어갑니다. [공식 공개](https://github.com/Tencent-Hunyuan/Hy-MT2#news) · [모델 카드](https://huggingface.co/tencent/Hy-MT2-1.8B) · [설치 가중치](https://huggingface.co/mlx-community/Hy-MT2-1.8B-4bit) |
| Google Gemini 3.5 Flash-Lite · API | 2026-07-21 정식 공개 | 본인 키로 연결하면 확정 자막을 번역합니다. 제품명, 숫자, 조판 용어를 보존하도록 지시합니다. [공개 기록](https://aistudio.google.com/docs/changelog#07-21-2026) · [모델 문서](https://aistudio.google.com/docs/models/gemini-3.5-flash-lite) |
| Google Cloud Translation Basic v2 · 기본 NMT API | 2016-11-15 NMT 도입 발표 · 2017-04-06 API 정식 제공 | 별도 Google Cloud 키로 연결하면 확정 자막을 번역합니다. Google이 관리하는 기본 NMT 서비스를 호출합니다. [도입 발표](https://blog.google/products-and-platforms/products/translate/found-translation-more-accurate-fluent-sentences-google-translate/) · [API 릴리스 기록](https://docs.cloud.google.com/translate/docs/release-notes#April_06_2017) · [API 문서](https://docs.cloud.google.com/translate/docs/reference/rest/v2/translate) |

## 개발 및 확인

설치 후 `./scripts/build-app.sh`로 `.build`에 앱을 빌드할 수 있습니다. `./scripts/check.sh`는 `ffmpeg`와 macOS의 한국어 음성 `Yuna`, 일본어 음성 `Kyoko`를 사용합니다.

```sh
./scripts/build-app.sh
./scripts/check.sh
./scripts/check.sh --hy-mt2  # Hy-MT2를 설치했을 때 실행
```

[기술 비교와 검증 기록](RESEARCH.md)
