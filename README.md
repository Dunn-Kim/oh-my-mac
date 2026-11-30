# oh-my-mac

Mac에 내장된 Apple Intelligence 온디바이스 모델을 터미널에서 쓰는 CLI입니다.
`siri`로 채팅하고, `siri code`로 현재 디렉터리의 코드를 읽고 고칩니다.

- Swift로 된 네이티브 프로그램입니다. 외부 의존성이 없습니다.
- 모델은 Mac 안에서만 돕니다. API 키와 구독이 필요 없습니다.
- 날씨, 뉴스 같은 실시간 정보는 웹 검색으로 가져옵니다. 인터넷 없이도 나머지 기능은 동작합니다.
- 파일 변경, 셸 실행, 웹 요청을 얼마나 확인받을지 권한 모드 네 가지로 고릅니다. Shift+Tab으로 전환합니다.
- 모델이 지금 무엇을 하는지(생각 중, 검색 중, 페이지 읽는 중) 진행 상황을 표시합니다.

## 요구 사항

- macOS 27 이상, Apple Silicon (macOS 27.2.1에서 개발 및 테스트)
- Apple Intelligence 사용 설정 (시스템 설정 → Apple Intelligence 및 Siri)
- Xcode 또는 Command Line Tools (`xcrun swiftc`와 `make`가 동작해야 함)

## 설치

```sh
git clone https://github.com/Dunn-Kim/oh-my-mac.git
cd oh-my-mac
make install
```

`make install`은 빌드한 뒤 `~/.local/bin/siri`에 symlink를 겁니다. `~/.local/bin`이 `PATH`에 없다면 셸 설정(`~/.zshrc`)에 추가합니다.

```sh
export PATH="$HOME/.local/bin:$PATH"
```

제거는 `rm ~/.local/bin/siri` 후 폴더를 지우면 됩니다.
symlink 방식이라 폴더를 옮기면 `make install`을 다시 실행해야 합니다.

## 사용

### 채팅

```sh
siri              # 채팅 세션 시작
siri "질문"        # 한 번 묻고 종료
echo "질문" | siri # 파이프 입력
```

```
$ siri
siri chat · AFM 3 Core Advanced · context 8192
[manual] ❯ 화씨 72도는 섭씨로 몇 도야?

● 화씨 72도는 섭씨 약 22.2도입니다.
[manual] ❯ 오늘 서울 날씨 알려줘
  ⎿ weather (wttr.in): 서울
    ? Allow for this session? [y/N] y

● 오늘 서울은 11°C, 체감 9°C, 습도 90%입니다. 최저 4°C, 최고 14°C이며 비 올 확률은 최대 31%입니다.
```

### 코딩

작업할 프로젝트 디렉터리에서 실행합니다.

```sh
cd ~/my-project
siri code          # 코딩 세션 시작
siri code "과제"    # 과제 하나 실행 후 종료
```

```
$ siri code
[manual] ❯ calc.py의 add 함수 버그를 고쳐줘.
  ⎿ read: calc.py
  ⎿ edit: /Users/me/my-project/calc.py
      -     return a - b
      +     return a + b
    ? Allow for this session? [y/N] y

● calc.py의 add 함수 수정 완료했습니다.
```

### 세션 명령

| 입력 | 동작 |
|---|---|
| Shift+Tab | 권한 모드 전환 (프롬프트 앞에 현재 모드 표시) |
| `/clear` | 대화와 허용 기록 초기화 |
| `/config` | 설정 보기 |
| `/config language <값>` | 응답 언어 설정. 다음 실행에도 유지 |
| Ctrl-D | 종료 |

### 응답 언어

기본값은 `auto`로, 질문한 언어로 답합니다. 고정하려면 세션에서 설정합니다.

```
[manual] ❯ /config language 한국어
  ⎿ language: Korean (ko)
[manual] ❯ /config language auto
  ⎿ language: auto (same as the question)
```

- 값은 `auto`, 언어 코드(`ko`, `en`, `ja` …), 언어 이름(`Korean`, `한국어`) 중 하나입니다.
- 설정은 `~/Library/Preferences/oh-my-mac.siri.plist`에 저장됩니다.
- 지시문만으로는 모델이 영어로 새는 일이 잦아서 프로그램이 직접 맞춥니다. 답의 앞부분으로 언어를 판별하고, 다르면 화면에 내보내지 않고 `⎿ translating to Korean…`을 띄운 뒤 번역해서 보여줍니다. 번역이 끼면 그 답은 조금 늦게 한꺼번에 나옵니다.
- "hi", "ok"처럼 짧아서 언어를 확신할 수 없는 입력은 직전 턴의 언어를 따릅니다.

### 화면 구성

질문, 시스템 메시지, 답변을 모양으로 구분합니다.

```
────────────────────────────────────────────────────────────
[manual] ❯ 맥도날드 신메뉴 알려줘
  ⎿ web search (DuckDuckGo, then opens the top results): 맥도날드 신메뉴
    ? Allow for this session? [y/N] y
      reading www.mcdonalds.co.kr
      reading m.blog.naver.com

● 맥도날드 신메뉴는 ...
  (3 steps, 17s)
────────────────────────────────────────────────────────────
[manual] ❯
```

| 표시 | 누구의 말 | 모양 |
|---|---|---|
| `❯` | 사용자 질문 | 굵은 글씨, 가로줄 다음 |
| `⎿` | 시스템: 모델이 실제로 한 동작과 진행 상황 | 흐린 글씨, 들여쓰기 |
| `?` | 시스템: 허용 여부를 묻는 확인 | 노란색 |
| `!` | 시스템: 차단, 거부, 오류, 초기화 알림 | 노란색 또는 빨간색 |
| `●` | 모델의 답변 | 빈 줄 다음, 보통 글씨. 문장마다 줄을 바꾸고 목록은 항목별로 한 줄 |

- 진행 중에는 `⎿ thinking…`, `⎿ searching…`, `⎿ reading page, part 1 of 2…`가 잠깐 보였다가 다음 출력이 나오면 지워집니다.
- 답이 끝나면 동작 수와 걸린 시간을 표시합니다.
- 파이프로 출력할 때는 색과 임시 표시 없이 일반 텍스트로 나옵니다.

## 권한 모드

세션 중 프롬프트에서 Shift+Tab을 누르면 `manual → accept edits → plan → auto` 순으로 바뀝니다. 시작할 때는 항상 `manual`입니다.

| 모드 | 파일 쓰기/수정 | 셸 명령 | 웹 요청 |
|---|---|---|---|
| `manual` | 확인 | 확인 | 확인 |
| `accept edits` | 확인 없이 실행 | 확인 | 확인 |
| `plan` | 거부 | 거부 | 확인 |
| `auto` | 확인 없이 실행 | 확인 없이 실행, **삭제 명령은 거부** | 확인 없이 실행 |

- `plan`은 아무것도 바꾸지 않습니다. 파일을 읽고 계획만 말하게 합니다.
- `auto`는 묻지 않고 실행하지만 파일을 지우는 셸 명령은 실행하지 않습니다: `rm`, `rmdir`, `unlink`, `shred`, `trash`, `find -delete`, `git clean`, `git rm`.
- `auto`의 삭제 차단은 명령 문자열을 검사하는 방식이며 샌드박스가 아닙니다. 스크립트 안이나 다른 언어(`python3 -c "os.remove(...)"`)로 숨긴 삭제, 파일을 덮어쓰는 명령(`> file`, `mv`)은 막지 못합니다. 믿기 어려운 작업은 `manual`로 하세요.
- 한 번만 실행하는 방식(`siri "질문"`, `siri code "과제"`)은 모드를 바꿀 수 없어 항상 `manual`입니다.

## 확인 규칙

위 표에서 "확인"인 동작은 아래 단위로 한 번씩 묻습니다.

모델이 쓸 수 있는 도구입니다. 웹 도구 세 개는 `siri`(채팅)에서, 파일·셸 도구 네 개는 `siri code`에서 쓰입니다. 도구를 한꺼번에 주면 모델이 파일 수정을 멈추는 문제가 있어 모드별로 나눴습니다.

| 도구 | 하는 일 | 확인 |
|---|---|---|
| `read` | 파일 읽기 | 프로젝트 디렉터리 안은 확인 없음, 밖은 파일마다 한 번 |
| `write` | 파일 생성/덮어쓰기 | 파일마다 한 번 |
| `edit` | 파일의 일부 텍스트 교체 | 파일마다 한 번 (`write`와 공유) |
| `bash` | 셸 명령 실행 | 명령마다 한 번. 글자가 하나라도 다르면 다시 확인 |
| `weather` | 현재 날씨와 오늘·내일 예보 (wttr.in) | 세션에 한 번 |
| `web_search` | DuckDuckGo 검색 후 상위 두 페이지를 열어 질문에 맞는 사실 추출 | 세션에 한 번 (`fetch`와 공유) |
| `fetch` | 웹 페이지 한 개를 열어 질문에 맞는 부분만 추출 | 세션에 한 번 |

- 확인 창의 기본값은 거부입니다. `y`를 입력해야 실행됩니다.
- `y`는 프로그램을 끝낼 때까지 기억됩니다. 다음 실행에서는 다시 묻습니다. 거부는 기억하지 않습니다.
- 확인 없이 진행된 동작도 `⎿` 줄로 항상 화면에 표시됩니다.
- `/clear`를 하면 기억한 허용도 지워집니다.
- 터미널이 없는 환경(파이프 입력 등)에서는 물어볼 수 없으므로 확인이 필요한 동작을 모두 거부합니다.

모델이 틀린 명령을 제안할 수 있습니다. 실행 전에 내용을 읽어 보세요.

웹 요청을 허용하면 검색어는 DuckDuckGo로, 도시 이름은 wttr.in으로, 주소는 해당 사이트로 전송됩니다. 도시를 말하지 않고 날씨를 물으면 wttr.in이 IP 주소로 위치를 추정합니다. 그 외의 대화 내용은 Mac 밖으로 나가지 않습니다.

## 한계

- **소형 모델입니다.** 간단한 수정과 짧은 스크립트는 되지만, 틀린 코드를 내거나 과제를 중간에 멈추는 일이 있습니다. 결과는 직접 확인하세요.
- **context가 8192 토큰입니다.** 대화가 길어져 한도를 넘으면 안내 문구를 띄우고 대화를 초기화합니다. 도구 결과는 2000자에서 잘립니다.
- **웹 결과를 잘못 요약할 수 있습니다.** 검색은 상위 5개 결과와 그중 앞 두 페이지의 앞 6,000자만 읽습니다. 자바스크립트로 그려지는 페이지는 내용을 읽지 못할 수 있습니다. 출처마다 수치가 다를 때 모델이 그중 하나만 골라 말하고, 내용을 틀리게 옮길 수도 있습니다. 중요한 정보는 출처를 직접 확인하세요. 웹 요청을 거부하거나 실패하면 실시간 정보는 답하지 못합니다.
- **말로만 "했습니다"라고 할 수 있습니다.** 도구 없이 코드 블록만 출력하면 자동으로 한 번 재촉하지만 전부 잡지는 못합니다. `⎿ edit`나 `⎿ write` 줄이 실제로 찍혔는지 확인하세요.
- 한국어 응답이 어색할 때가 있습니다. 다른 언어로 나온 답을 번역해 보여줄 때는 고유명사나 표현이 틀어질 수 있습니다.

## 동작 방식

Apple의 `FoundationModels` 프레임워크로 시스템 모델(`SystemLanguageModel`)을 직접 호출합니다.
도구 실행 루프는 프레임워크가 제공하고, 이 프로그램은 도구 일곱 개와 실행 전 확인만 구현합니다.
웹 검색은 API 키 없이 DuckDuckGo의 HTML 페이지에서 결과 목록을 뽑습니다.
웹 페이지는 대화에 그대로 넣기에는 너무 커서, 별도의 짧은 모델 호출이 페이지를 3000자씩 읽고 질문에 맞는 사실만 추려 대화로 돌려줍니다.

## 개발

```sh
make          # ./siri 빌드
make test     # 자체 점검 (모델과 네트워크 없이 동작)
SIRI_DEBUG=1 ./siri   # 도구가 모델에 넘긴 결과도 함께 표시
```

소스는 `Sources/siri/` 아래에 역할별로 나뉘어 있습니다.

```
Sources/siri/
├── main.swift            시작, 인자 처리, 입력 루프
├── Commands.swift        /clear, /config
├── Chat.swift            한 턴의 진행: 지시문, 스트리밍, 자동 재촉
├── SelfTest.swift        자체 점검
├── Console/              화면 출력, 답변 줄바꿈, 키 입력
├── Permissions/          권한 모드, 확인, 삭제 명령 차단
├── Language/             응답 언어 판별, 번역, 설정
└── Tools/                bash, read, write, edit, web_search, fetch, weather
```

무엇을 고치려면 어느 파일을 보면 되는지는 `CLAUDE.md`의 표에 있습니다.
