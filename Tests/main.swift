import Foundation

func check(_ input: String, _ expected: String?) {
    let got = destination(for: input)?.absoluteString
    if got != expected {
        print("FAIL \(input): got \(got ?? "nil"), expected \(expected ?? "nil")")
        exit(1)
    }
}

check("  ", nil)
check("apple.com", "https://apple.com")
check(" example.com/a?b=c#d ", "https://example.com/a?b=c#d")
check("http://example.com", "http://example.com")
check("localhost:3000/x", "http://localhost:3000/x")
check("192.168.1.1", "http://192.168.1.1")
check("[::1]:8080", "http://[::1]:8080")
check("3.14", "https://duckduckgo.com/?q=3.14")
check("c++ & rust", "https://duckduckgo.com/?q=c%2B%2B%20%26%20rust")
check("what is apple.com", "https://duckduckgo.com/?q=what%20is%20apple.com")
check("me@example.com", "https://duckduckgo.com/?q=me@example.com")
check("javascript:alert(1)", "https://duckduckgo.com/?q=javascript:alert(1)")
check("file:///etc/passwd", "https://duckduckgo.com/?q=file:///etc/passwd")
print("Address tests passed")
