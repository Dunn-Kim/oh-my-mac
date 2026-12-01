# oh-my-mac

내 Mac에서 도는 비서 앱 **Oh My Mac**입니다. 두뇌가 될 모델은 고를 수 있습니다.

- **Apple 온디바이스 모델:** 설치 후 바로. 계정, 키, 비용 없음
- **로컬 LLM:** Ollama나 LM Studio로 내려받은 모델. 대화가 Mac 밖으로 나가지 않음
- **쓰고 있는 AI 구독:** Claude Code(Claude 구독), Codex CLI(ChatGPT 구독)에 로그인해 두었다면 그대로
- **AI 서비스 API 키:** OpenAI, Google Gemini, OpenRouter 등

어느 모델이든 같은 비서입니다. 날씨, 캘린더 일정, 웹 검색 도구와 허용 확인, 응답 언어 처리는 앱이 맡고, 모델은 판단과 답만 합니다.

```
                                              오늘 서울 날씨 알려줘
⎿ weather (wttr.in): 서울
? Allow for this conversation?                       [Deny] [Allow]

서울의 현재 기온은 11°C, 체감 온도는 9°C입니다. 오늘 최저 4°C, 최고 14°C이며
비 올 확률은 최대 31%입니다.
1 step, 4s
```

- 기본 모델(Apple)은 Mac 안에서만 돕니다. API 키, 계정, 구독이 필요 없고 사용량 한도도 없습니다.
- Swift로 된 네이티브 앱입니다. 외부 의존성이 없고 Xcode 프로젝트 없이 `make`로 빌드합니다.
- 날씨와 웹 검색으로 실시간 정보를, 캘린더에서 일정을 가져옵니다. 인터넷이 없어도 나머지는 동작합니다.
- 웹 요청과 캘린더 읽기는 허용 버튼을 눌러야 실행됩니다.
- 모델은 Settings에서 바꿉니다. [모델 바꾸기](#모델-바꾸기)를 보세요.

**먼저 알아둘 것:** Apple 내장 모델은 소형이고 한 번에 다룰 수 있는 분량이 8192 토큰입니다. 간단한 질문에는 쓸 만하지만 틀린 답을 자주 냅니다. 더 나은 답이 필요하면 로컬 LLM이나 AI 서비스로 바꾸세요. 자세한 내용은 [한계](#한계)를 보세요.

## 목차

- [요구 사항](#요구-사항)
- [설치](#설치)
- [사용법](#사용법)
- [허용](#허용)
- [한계](#한계)
- [문제 해결](#문제-해결)
- [개발](#개발)
- [라이선스](#라이선스)

## 요구 사항

| 항목 | 조건 |
|---|---|
| macOS | 27 이상. macOS 27.2.1에서 개발하고 테스트했습니다 |
| 하드웨어 | Apple Silicon, Apple Intelligence 지원 기기. 다른 모델만 쓴다면 Apple Intelligence는 필요 없습니다 |
| 설정 | 시스템 설정 → Apple Intelligence 및 Siri에서 Apple Intelligence 켜기 (내장 모델을 쓸 때) |
| 빌드 도구 | Xcode. `xcrun swiftc`와 `make`가 동작해야 합니다 |

macOS 26에는 같은 프레임워크가 있지만 이 앱은 macOS 27에서 추가된 API를 써서 빌드되지 않습니다.

## 설치

```sh
git clone https://github.com/Dunn-Kim/oh-my-mac.git
cd oh-my-mac
make install
```

`make install`은 앱을 빌드해 `~/Applications/Oh My Mac.app`에 복사합니다. Launchpad나 Spotlight에서 "Oh My Mac"으로 엽니다.

설치를 확인합니다.

```sh
make test     # ok 가 나오면 빌드 정상
make run      # 저장소 폴더의 앱을 바로 실행
```

| 작업 | 방법 |
|---|---|
| 업데이트 | 저장소 폴더에서 `git pull && make install`. 실행 중인 앱은 끄고 다시 엽니다 |
| 제거 | `~/Applications/Oh My Mac.app`과 저장소 폴더 삭제. 설정까지 지우려면 `defaults delete oh-my-mac.siri` |

앱은 내 Mac에서만 쓰도록 ad hoc 서명됩니다. 다른 Mac에 복사하면 Gatekeeper가 막습니다. 그 Mac에서 직접 빌드하세요.

## 사용법

창 아래 입력란에 묻고 Return을 누릅니다. 답은 생성되는 대로 이어서 보입니다. 앞의 대화를 기억합니다.

| 도구 | 하는 일 |
|---|---|
| `weather` | 현재 날씨와 오늘·내일 예보 (wttr.in) |
| `calendar` | 캘린더 앱의 일정을 오늘부터 며칠 치 읽음. 읽기만 하고 바꾸지 않음 |
| `web_search` | DuckDuckGo로 검색한 뒤 상위 두 페이지를 열어 질문에 맞는 사실을 추림 |
| `fetch` | 웹 페이지 한 개를 열어 질문에 맞는 부분을 추림 |

| 조작 | 동작 |
|---|---|
| Return | 보내기 |
| Stop | 진행 중인 답을 멈춤 |
| New Chat (⌘N) | 대화와 허용 기록 초기화 |
| Ask first / Auto | 웹 요청과 캘린더 읽기를 물어보고 할지, 바로 할지. [허용](#허용) |
| Settings (⌘,) | 응답 언어, 모델 |

### 캘린더

"이번 주 일정 알려줘", "내일 일정 있어?"처럼 물으면 캘린더 앱(iCloud, Google 등 Mac에 연결된 모든 캘린더)의 일정을 읽습니다.

- 처음 읽을 때 macOS가 캘린더 접근을 허용할지 묻습니다. 거부했다면 시스템 설정 → 개인정보 보호 및 보안 → 캘린더에서 Oh My Mac을 켜세요.
- 날짜는 모델이 계산하지 않습니다. 모델은 질문에 쓴 표현("내일", "다음 주 화요일", "이번 주말")을 그대로 넘기고, 날짜는 macOS가 계산합니다. 작은 모델이 날짜를 세면 자주 틀려서입니다.
- 동작 줄에 모델이 넘긴 표현과 계산된 날짜가 함께 보입니다: `calendar "내일": 2026-12-02 Wed to 2026-12-02 Wed`. 모델이 표현을 옮기지 않고 날짜를 지어내면 범위가 틀릴 수 있으니 이 줄을 확인하세요.
- 한 번에 최대 31일 치를 읽습니다. 일정을 만들거나 바꾸지는 않습니다.

### 응답 언어

기본값은 질문한 언어로 답하는 것입니다. Settings에서 한 언어로 고정할 수 있습니다.

- 모델이 다른 언어로 답하면 화면에 내보내지 않고 `translating to Korean…`을 띄운 뒤 번역해서 보여줍니다. 이 경우 답이 조금 늦게 한꺼번에 나옵니다.
- "hi", "ok"처럼 짧아서 언어를 확신할 수 없는 입력은 직전 질문의 언어를 따릅니다.

### 모델 바꾸기

Settings(⌘,)의 Model에서 고릅니다. **Apple on-device model**이 기본값입니다.

#### 구독으로 쓰는 AI: Claude Code, Codex CLI

1. 터미널에서 `claude`(Claude Code) 또는 `codex`(Codex CLI)를 설치하고 각자의 구독 계정으로 로그인해 둡니다.
2. Settings에서 **Claude Code, with your Claude subscription** 또는 **Codex CLI, with your ChatGPT subscription**을 고릅니다. Model은 비우면 그 프로그램의 기본 모델입니다(예: `sonnet`, `opus`).
3. **Use This Model**을 누르면 짧은 요청 한 번으로 설치와 로그인을 확인한 뒤 바꿉니다.

- 앱은 로그인 정보를 다루지 않습니다. 사용자가 로그인해 둔 공식 프로그램을 질문마다 한 번씩 실행할 뿐입니다.
- 그 프로그램의 자체 도구(파일, 셸, MCP)는 끄고 빈 임시 폴더에서 실행합니다. Claude Code는 사용자 설정·훅·플러그인도 읽지 않게 합니다. 날씨·캘린더·검색은 앱의 도구를 쓰고, 허용 확인도 그대로입니다.
- 답은 다 만들어진 뒤 한꺼번에 나옵니다. 측정한 시간은 Claude Code 2~5초, Codex 8~13초였습니다. Codex는 한 번에 2만 토큰 넘게 써서 구독 사용량이 빨리 줄어듭니다.
- 질문마다 구독 사용량이 듭니다. 웹 검색은 페이지를 읽는 요청을 따로 더 씁니다.
- 대화와 도구 결과(캘린더 일정 포함)가 Anthropic이나 OpenAI로 갑니다.
- 구독을 이런 식으로 쓰는 것이 각 회사 약관에 맞는지는 직접 확인하세요. 앱은 공식 프로그램을 실행만 하지만, 약관 해석은 확인하지 못했습니다.

#### 로컬 LLM, AI 서비스 API 키

**A local server, or an AI service with an API key**를 고른 뒤 아래처럼 연결합니다. 앱은 OpenAI 호환 API(`/chat/completions`)로 말하므로, 그 API를 제공하는 곳이면 어디든 됩니다.

1. **Server**에 주소를 적습니다. AI 서비스라면 **API key**도 적습니다.
2. **Refresh**를 누르면 그 서버가 제공하는 모델 목록이 **Name**에 나옵니다.
3. 모델을 고르고 **Use This Model**을 누릅니다. 창 제목 아래에 지금 쓰는 모델이 보입니다.
4. Apple 모델로 돌아가려면 **Apple on-device model**을 고르고 같은 버튼을 누릅니다.

| 쓰려는 것 | Server | API key |
|---|---|---|
| Ollama (로컬) | `http://localhost:11434/v1` (처음 값) | 비움 |
| LM Studio (로컬) | `http://localhost:1234/v1` | 비움 |
| mlx_lm.server, llama.cpp `llama-server` (로컬) | `http://localhost:8080/v1` | 비움 |
| OpenAI | `https://api.openai.com/v1` | OpenAI API 키 |
| Google Gemini | `https://generativelanguage.googleapis.com/v1beta/openai` | Gemini API 키 |
| OpenRouter (여러 회사 모델) | `https://openrouter.ai/api/v1` | OpenRouter 키 |

AI 서비스 주소는 각 회사가 밝힌 OpenAI 호환 주소입니다. 이 앱으로는 키를 요구하는 가짜 서버와 로컬 서버까지만 시험했고, 위 서비스에 실제로 연결해 보지는 않았습니다. Anthropic(Claude)도 OpenAI 호환 주소(`https://api.anthropic.com/v1`)가 있지만, Anthropic은 이 방식을 시험용으로 안내하고 모델 목록 조회가 되는지 확인하지 못했습니다.

로컬 LLM은 이렇게 준비합니다(Ollama의 예).

```sh
brew install ollama
brew services start ollama   # 서버 시작. 로그인할 때마다 자동 실행
ollama pull gemma3           # 모델 내려받기. 도구 호출을 지원하는 모델을 고르세요
```

- 구독 요금제(ChatGPT Plus, Claude Pro·Max 등)는 API 키를 주지 않으므로 이 방식이 아니라 위의 **구독으로 쓰는 AI**로 연결합니다.
- **API 키는 macOS 키체인에 저장합니다.** 설정 파일에는 남지 않습니다. 다시 빌드한 앱은 macOS가 다른 앱으로 보아 키체인 접근을 한 번 더 물을 수 있습니다.
- **AI 서비스를 쓰면 대화가 그 회사로 갑니다.** 질문, 답, 도구 결과(캘린더 일정, 읽은 웹 페이지 포함)가 전송됩니다. 일정을 밖으로 보내고 싶지 않으면 Apple 모델이나 로컬 LLM을 쓰세요.
- 모델을 바꾸면 대화가 새로 시작됩니다. 선택은 다음 실행에도 유지됩니다.
- 앱을 열 때 서버에 연결되지 않거나 그 모델이 목록에 없으면 안내를 띄우고 Apple 모델로 실행합니다.
- 날씨, 캘린더, 검색 도구를 쓰려면 도구 호출(tool calling)을 지원하는 모델이어야 합니다. 지원하지 않는 모델은 도구 없이 답만 합니다.
- 한 번에 다루는 분량은 모델과 서버 설정을 따릅니다. 예를 들어 Ollama는 `OLLAMA_CONTEXT_LENGTH`로 정합니다.
- 생각 과정을 답과 따로 보내는 서버라면 생각 과정은 표시하지 않습니다. 본문에 `<think>` 태그로 섞어 보내는 서버에서는 그대로 보일 수 있습니다.
- 이미지 입력은 지원하지 않습니다. 로컬 LLM의 품질과 속도는 모델과 Mac의 메모리에 달렸습니다. 4bit로 양자화한 8B 모델은 메모리를 약 5GB 씁니다.

### 화면 읽는 법

| 표시 | 누구의 말 | 모양 |
|---|---|---|
| 오른쪽 말풍선 | 사용자의 질문 | 색 배경 |
| `⎿` | 앱: 모델이 실제로 한 동작 | 흐린 고정폭 글씨 |
| 아래쪽 노란 막대 | 앱: 허용 여부 확인 | Deny, Allow 버튼 |
| 느낌표 아이콘 | 앱: 차단, 거부, 오류, 초기화 알림 | 주황색 또는 빨간색 |
| 왼쪽 본문 | 모델의 답변 | 굵게, 링크, `코드`를 표시. 선택해서 복사 가능 |

- 진행 중에는 입력란 위에 `thinking…`, `searching…`, `reading page, part 1 of 2…`가 잠깐 보였다가 사라집니다.
- 답이 끝나면 `3 steps, 17s`처럼 동작 수와 걸린 시간을 표시합니다.

## 허용

창 위 오른쪽에서 고릅니다. 앱을 열 때는 항상 **Ask first**입니다.

| 모드 | 날씨, 웹 검색, 캘린더 읽기 |
|---|---|
| Ask first | 아래쪽 막대에서 Allow를 눌러야 실행 |
| Auto | 묻지 않고 바로 실행. 단 페이지 열기(`fetch`)는 매번 물음 |

`Allow`를 누르면 그 대화가 끝날 때까지 기억합니다.

| 동작 | 다시 묻지 않는 범위 |
|---|---|
| 날씨 조회 | 대화 전체 |
| 웹 검색 | 대화 전체 |
| 페이지 열기 (`fetch`) | 기억하지 않음. 모드와 상관없이 매번 물음 |
| 캘린더 읽기 | 대화 전체 |

- 막대에는 무엇을 허용하는지(예: `weather (wttr.in): 서울`)가 함께 보입니다. 모델이 두 동작을 한꺼번에 요청하면 하나씩 차례로 묻습니다.
- 기본값은 거부입니다. Return으로는 허용되지 않고, Esc는 Deny입니다.
- 거부는 기억하지 않습니다. New Chat을 누르거나 앱을 다시 열면 허용도 지워집니다.
- 허용 없이 진행된 동작도 `⎿` 줄로 항상 화면에 남습니다.
- 캘린더는 이 허용과 별개로 macOS의 캘린더 접근 허용도 한 번 필요합니다.
- 페이지 열기는 모델이 고른 주소로 요청을 보냅니다. 읽은 웹 페이지가 모델에게 일정을 담은 주소를 열라고 시킬 수 있어서, Auto에서도 주소를 보여 주고 매번 묻습니다.

### Mac 밖으로 나가는 정보

- 웹 검색을 허용하면 검색어가 DuckDuckGo로, 열어보는 페이지의 주소가 해당 사이트로 전송됩니다. `http://`로만 열리는 사이트는 암호화 없이 가져옵니다.
- 날씨를 허용하면 도시 이름이 wttr.in으로 전송됩니다. 도시를 말하지 않으면 wttr.in이 IP 주소로 위치를 추정합니다.
- 캘린더 일정은 모델에게만 전달됩니다. 내장 모델이라면 Mac 밖으로 나가지 않습니다.
- 로컬 LLM이나 AI 서비스를 쓰면 대화 내용과 도구 결과(캘린더 일정 포함)가 설정한 서버 주소로 전송됩니다. `localhost`라면 Mac 안에 머뭅니다. AI 서비스 주소라면 그 회사로 나가고, 다른 컴퓨터의 `http://` 주소는 암호화되지 않습니다. API 키는 그 서버에만 보냅니다.
- 그 외의 대화 내용은 Mac 밖으로 나가지 않습니다.

## 한계

쓰기 전에 읽어 두세요. 대부분은 내장 모델이 작다는 데서 옵니다.

### 모델

- **틀린 답을 자신 있게 말합니다.** 테스트 중에 광역시 목록에 서울을 넣었습니다. 사실은 직접 확인하세요.
- **도구 결과를 잘못 읽을 때가 있습니다.** 테스트에서 13–15시 일정이 있는 날을 "오후는 비어 있다"고 답했습니다. 일정은 `⎿` 아래 원본과 대조하세요.
- **한 번에 8192 토큰만 다룹니다.** 대화가 한도를 넘으면 안내 문구를 띄우고 대화를 통째로 초기화합니다. 긴 대화에서는 앞의 내용을 잃습니다.
- **말로만 하겠다고 할 때가 있습니다.** 도구를 쓰지 않고 "확인해 볼게요"로 끝나면 `the model only said it would check`를 띄우고 한 번 다시 시킵니다. 전부 잡지는 못하니 `⎿` 줄이 찍혔는지 확인하세요.
- **계산이 틀립니다.** 테스트에서 "1부터 10까지 더하면?"에 11, 45, 50이라고 답했습니다.
- **한국어가 어색합니다.** 묻지 않은 자기소개("저는 애플에서 개발한 모델입니다")를 붙이기도 합니다. 번역을 거친 답은 고유명사가 틀어질 수 있습니다.
- 최신 사건과 인물에 대한 지식은 모델 학습 시점까지입니다. 웹 검색을 거치지 않은 답은 오래된 정보일 수 있습니다.
- 이미지 입력과 추론 강도 조절은 지원하지 않습니다.

### 웹 검색

- **요약이 틀릴 수 있습니다.** 검색은 상위 5개 결과와 그중 앞 두 페이지의 앞 6000자만 읽고, 모델이 그 내용을 잘못 옮길 수 있습니다. 출처마다 수치가 다르면 하나만 골라 말하고 어느 출처인지 밝히지 않습니다.
- 자바스크립트로 그려지는 페이지는 내용을 읽지 못합니다.
- DuckDuckGo의 공식 API가 아니라 검색 페이지를 읽는 방식입니다. 짧은 시간에 많이 요청하면 차단될 수 있고, 페이지 구조가 바뀌면 검색이 깨집니다.
- 검색 한 번에 10초 안팎이 걸립니다.

### 앱

- 대화는 저장되지 않습니다. 앱을 끄면 사라지고, 이전 대화를 이어갈 수 없습니다.
- 창은 하나입니다. 여러 대화를 동시에 열 수 없습니다.
- 답이 나오는 동안에는 위로 스크롤해 둬도 새 줄이 올 때마다 맨 아래로 내려갑니다.
- 표, 목록 같은 블록 마크다운은 그대로 글자로 보입니다. 굵게, 링크, `코드`만 표시됩니다.
- 안내 문구와 메뉴는 영어로만 나옵니다.

## 문제 해결

| 증상 | 원인과 조치 |
|---|---|
| `On-device model unavailable: …` | Apple Intelligence가 꺼져 있거나, 모델을 내려받는 중이거나, 지원하지 않는 기기입니다. 시스템 설정 → Apple Intelligence 및 Siri를 확인하거나, Settings에서 다른 모델을 고르세요 |
| `claude stopped with code …` / `codex stopped with code …` | 프로그램이 없거나 로그인이 풀렸습니다. 터미널에서 `claude` 또는 `codex`를 실행해 다시 로그인하세요. Claude Code의 로그인은 만료될 수 있어서, 오래 쓰려면 `claude setup-token`을 안내합니다 |
| `… refused the API key (HTTP 401)` | 키가 틀렸거나 만료됐습니다. Settings에서 키를 다시 적으세요 |
| `… is not available at …: using Apple's model` | 앱을 열 때 모델 서버가 꺼져 있었거나 그 모델이 서버에 없습니다. 서버를 켜고(`brew services start ollama`) 앱을 다시 여세요 |
| Settings에 `No model server answers at …` | 서버가 켜져 있는지, 주소와 포트가 맞는지 확인하세요 |
| `the model gave no answer; ask again` | 생각 과정만 내고 답을 비운 경우입니다(로컬 LLM에서 봄). 다시 물어보세요 |
| `no calendar access` | macOS 캘린더 접근을 거부했습니다. 시스템 설정 → 개인정보 보호 및 보안 → 캘린더에서 Oh My Mac을 켜세요 |
| 다시 빌드한 뒤 캘린더 접근을 또 물음 | ad hoc 서명은 빌드마다 바뀌어 macOS가 다른 앱으로 봅니다. 다시 허용하세요 |
| `make` 중 `xcrun: error` 또는 `plugin for module 'FoundationModelsMacros' not found` | Command Line Tools만으로는 빌드되지 않습니다. Xcode를 설치하고 `sudo xcode-select -s /Applications/Xcode.app`, 또는 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer make` |
| 빌드 오류로 API를 찾지 못함 | macOS 27 미만이거나 Xcode가 오래됐습니다 |
| 검색 결과가 `No results`만 나옴 | DuckDuckGo가 요청을 막았거나 페이지 구조가 바뀌었습니다. 잠시 뒤 다시 시도하세요 |
| 답이 엉뚱한 언어로 나옴 | Settings에서 응답 언어를 고정하세요 |
| 모델이 받은 도구 결과를 보고 싶음 | `SIRI_DEBUG=1 "Oh My Mac.app/Contents/MacOS/OhMyMac"`로 실행 |

## 개발

```sh
make          # Oh My Mac.app 빌드
make test     # 자체 점검. 모델과 네트워크 없이 동작합니다
make run      # 빌드한 앱 실행
"Oh My Mac.app/Contents/MacOS/OhMyMac" --ask "질문"   # 창 없이 한 턴 실행. 허용 질문은 모두 거부
```

Apple의 `FoundationModels` 프레임워크로 시스템 모델(`SystemLanguageModel`)을 직접 호출합니다. 로컬 LLM과 AI 서비스는 같은 프레임워크의 `LanguageModel` 프로토콜을 구현한 OpenAI 호환 브리지(`ServerModel`)로 연결하므로, 도구와 세션 코드는 모델과 상관없이 같습니다. 도구 실행 루프는 프레임워크가 제공하고, 이 앱은 도구와 실행 전 확인을 구현합니다. 웹 페이지는 대화에 그대로 넣기에는 너무 커서, 별도의 짧은 모델 호출이 페이지를 3000자씩 읽고 질문에 맞는 사실만 추려 대화로 돌려줍니다.

화면은 SwiftUI입니다. Xcode 프로젝트 없이 `swiftc`로 실행 파일을 만들고 `Info.plist`와 함께 `.app` 번들로 묶어 ad hoc 서명합니다.

```
Sources/siri/
├── App/                  앱 진입점, 채팅 창, Settings 창
├── Chat.swift            한 턴의 진행: 지시문, 스트리밍, 자동 재촉
├── SelfTest.swift        자체 점검 (--selftest)
├── Console/              화면에 보이는 모든 줄과 허용 질문
├── Permissions/          허용 모드(Ask first, Auto), 확인
├── Language/             응답 언어 판별, 번역, 설정
├── Model/                모델 브리지: OpenAI 호환(로컬 LLM·API 키), 구독 CLI(Claude Code·Codex)
└── Tools/                weather, calendar, web_search, fetch
```

무엇을 고치려면 어느 파일을 보면 되는지는 [`CLAUDE.md`](CLAUDE.md)의 표에 있습니다.

## 라이선스

[MIT](LICENSE). 저작권 표시와 라이선스 문구를 남기면 사용, 수정, 재배포, 상업적 이용이 모두 자유입니다.
