# oh-my-mac

Mac에 내장된 Apple Intelligence 온디바이스 모델을 터미널에서 쓰는 CLI입니다.
`siri`로 채팅하고, `siri code`로 현재 디렉터리의 코드를 읽고 고칩니다.

- Swift 파일 하나(`siri.swift`)로 된 네이티브 프로그램입니다. 외부 의존성이 없습니다.
- 모델은 Mac 안에서만 돕니다. API 키, 구독, 인터넷 연결이 필요 없습니다.
- 파일 변경과 셸 실행은 매번 사용자 확인을 받습니다.

## 요구 사항

- macOS 27 이상, Apple Silicon (macOS 27.2.1에서 개발 및 테스트)
- Apple Intelligence 사용 설정 (시스템 설정 → Apple Intelligence 및 Siri)
- Xcode 또는 Command Line Tools (`xcrun swiftc`가 동작해야 함)

## 설치

```sh
git clone https://github.com/Dunn-Kim/oh-my-mac.git
cd oh-my-mac
xcrun swiftc -O siri.swift -o siri
mkdir -p ~/.local/bin && ln -sf "$PWD/siri" ~/.local/bin/siri
```

`~/.local/bin`이 `PATH`에 없다면 셸 설정(`~/.zshrc`)에 추가합니다.

```sh
export PATH="$HOME/.local/bin:$PATH"
```

제거는 `rm ~/.local/bin/siri` 후 폴더를 지우면 됩니다.
symlink 방식이라 폴더를 옮기면 `ln -sf`를 다시 실행해야 합니다.

## 사용

### 채팅

```sh
siri              # 채팅 세션 시작
siri "질문"        # 한 번 묻고 종료
echo "질문" | siri # 파이프 입력
```

```
$ siri
AFM 3 Core Advanced, context 8192, chat mode. /clear resets, Ctrl-D quits.
> 화씨 72도는 섭씨로 몇 도야?
화씨 72도는 섭씨 약 22.2도입니다.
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
> calc.py의 add 함수 버그를 고쳐줘.
⏺ read: calc.py
⏺ edit: /Users/me/my-project/calc.py
- return a - b
+ return a + b
Allow? [y/N] y
calc.py의 add 함수 수정 완료했습니다.
```

### 세션 명령

| 입력 | 동작 |
|---|---|
| `/clear` | 대화 초기화 |
| Ctrl-D | 종료 |

## 권한 확인

`siri code`에서 모델이 쓸 수 있는 도구는 네 가지입니다.

| 도구 | 하는 일 | 확인 |
|---|---|---|
| `read` | 파일 읽기 | 프로젝트 디렉터리 안은 확인 없음, 밖은 매번 확인 |
| `write` | 파일 생성/덮어쓰기 | 매번 확인 |
| `edit` | 파일의 일부 텍스트 교체 | 매번 확인 |
| `bash` | 셸 명령 실행 | 매번 확인 |

- 확인 창의 기본값은 거부입니다. `y`를 입력해야 실행됩니다.
- 확인을 끄는 옵션은 없습니다.
- 터미널이 없는 환경(파이프 입력 등)에서는 물어볼 수 없으므로 확인이 필요한 동작을 모두 거부합니다.

모델이 틀린 명령을 제안할 수 있습니다. 실행 전에 내용을 읽어 보세요.

## 한계

- **소형 모델입니다.** 간단한 수정과 짧은 스크립트는 되지만, 틀린 코드를 내거나 과제를 중간에 멈추는 일이 있습니다. 결과는 직접 확인하세요.
- **context가 8192 토큰입니다.** 대화가 길어져 한도를 넘으면 안내 문구를 띄우고 대화를 초기화합니다. 도구 결과는 2000자에서 잘립니다.
- **인터넷에 연결되지 않습니다.** 날씨, 뉴스, 시세 같은 실시간 정보는 답하지 못합니다. 현재 날짜와 시각만 알고 있습니다.
- **말로만 "했습니다"라고 할 수 있습니다.** 도구 없이 코드 블록만 출력하면 자동으로 한 번 재촉하지만 전부 잡지는 못합니다. `⏺ edit`나 `⏺ write` 줄이 실제로 찍혔는지 확인하세요.
- 한국어 응답이 어색하거나 영어로 나올 때가 있습니다.

## 동작 방식

Apple의 `FoundationModels` 프레임워크로 시스템 모델(`SystemLanguageModel`)을 직접 호출합니다.
도구 실행 루프는 프레임워크가 제공하고, 이 프로그램은 도구 네 개와 실행 전 확인만 구현합니다.
