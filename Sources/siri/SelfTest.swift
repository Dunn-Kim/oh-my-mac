/// `siri selftest`: checks the pure logic that guards safety and language. Needs no model and no network.
func runSelfTest() {
  for c in ["rm a", "rm -rf /", "sudo rm x", "ls; rm x", "ls && rmdir d", "echo $(rm x)", "find . -name '*.o' -delete",
            "git clean -fd", "git rm a.py", "unlink f", "trash f", "shred -u f", "ls | xargs rm"] {
    precondition(Permissions.deletes(c), "should block: \(c)")
  }
  for c in ["ls -la", "python3 calc.py", "git status", "cat form.txt", "npm run format", "grep -rm1 x .", "echo permanent"] {
    precondition(!Permissions.deletes(c), "should allow: \(c)")
  }
  precondition(ReplyLanguage.detect("hi") == nil && ReplyLanguage.detect("ok") == nil, "short input must not be guessed")
  precondition(ReplyLanguage.detect("kfc 행사 메뉴를 알려줘") == "ko" && ReplyLanguage.detect("그럼 버거킹은?") == "ko")
  precondition(ReplyLanguage.detect("오늘 날씨를 알려줘") == "ko" && ReplyLanguage.detect("What is the weather like today?") == "en")
  precondition(ReplyLanguage.detect("KFC의 진행 중인 이벤트는 다음과 같습니다 ```print('hello world, this is code')```") == "ko")
  precondition(ReplyLanguage.differs("The capital of Korea is Seoul, a large city.", from: "ko"))
  precondition(!ReplyLanguage.differs("ok", from: "ko"), "unknown language is not a mismatch")
  precondition(ReplyLanguage.parse("한국어") == "ko" && ReplyLanguage.parse("Korean") == "ko" && ReplyLanguage.parse("EN") == "en")
  precondition(ReplyLanguage.parse("auto") == "auto" && ReplyLanguage.parse("klingon") == nil)
  precondition(Web.plainText("<p>a&amp;b</p><script>x()</script> <b>c</b>") == "a&b c")
  precondition(Web.captures("<a href=\"([^\"]+)\">(.*?)</a>", in: "<a href=\"u\">t</a>") == [["u", "t"]])
  precondition(ToolSupport.clip(String(repeating: "x", count: 5000)).count < 2200)
  precondition(Console.layout("했다. 나요! 다?") == "했다.\n  나요!\n  다?")
  precondition(Console.layout("가. 서울\n나. 부산") == "가. 서울\n  나. 부산", "Korean list markers stay with their item")
  precondition(Console.layout("A. Paris e.g. this U.S. dollars") == "A. Paris e.g. this U.S. dollars")
  precondition(Console.layout("Run `echo Hi. Bye` now. Ok") == "Run `echo Hi. Bye` now.\n  Ok", "inline code is not split")
  precondition(Console.layout("1. one 2. two costs 3.5 dollars") == "1. one 2. two costs 3.5 dollars", "list numbers and decimals stay")
  precondition(Console.layout("- a\n- b") == "- a\n  - b")
  precondition(Console.layout("Run. ```a. b\nc``` Done. Ok") == "Run.\n  ```a. b\nc``` Done.\n  Ok", "code blocks are untouched")
  // Streaming: the layout of an earlier snapshot is always a prefix of the layout of a later one.
  for streamed in ["첫 문장입니다. 둘째 문장입니다. 셋째", "Run. ```a. b\nc``` Done. Ok", "a\nb. c", "Use `x. y` here.  Then go. "] {
    for n in 0...streamed.count {
      precondition(Console.layout(streamed).hasPrefix(Console.layout(String(streamed.prefix(n)))), "not prefix-stable: \(streamed) at \(n)")
    }
  }
  print("ok")
}
