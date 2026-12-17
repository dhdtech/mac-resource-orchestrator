import Testing
@testable import OrchestratorCore

/// Real Claude Code copy from tmux/iTerm2: ragged word-wrapped lines with
/// 4-space continuations and a partial first line.
private let realSample = [
    "Fable i want a full security audit on my Macbook and everything related/cnnected to it. This night someone got my openAI Key for Quotery priject (Used on project containers, but probably also addded to",
    "    .env files and also.zshrc)  - So i dont know where the leak came from. But I Know where i can enforce more security. I want a complete status panel on a PDF with the security findings on this MAC. Tak",
    "    special care on GithubProjects that may conain any sort of .env files containing credentials, backup files storing credentials (I have saw agents creating a bak file with all secrets from a deployed",
    "    environment) that could be left alone on this mac. The PDF should result on a table of findings, level of severity and also the mitigation possibilities. I currentlu use bitwarden as my password",
    "    manager and also already pay for their Secrets Manager. I Also have AWS account where we could store SM. I Also have a cloud environmnt that could be used. Lets consider always the most secure",
    "    approach. One thing you need to consider when proposing enforce security: I have tens of terminals running on myu machine runnin claude/codex among other that do autonomous development and require api",
    "    keys to work, authenticated CLI like gh for example. I cant bkock these processes to move forward by asking password every single time since this would lead to hundresds of request on a day. So we need",
    "    the max security possible without break the harness autonomy."
].joined(separator: "\n")

private let realSampleRepaired = "Fable i want a full security audit on my Macbook and everything related/cnnected to it. This night someone got my openAI Key for Quotery priject (Used on project containers, but probably also addded to .env files and also.zshrc)  - So i dont know where the leak came from. But I Know where i can enforce more security. I want a complete status panel on a PDF with the security findings on this MAC. Tak special care on GithubProjects that may conain any sort of .env files containing credentials, backup files storing credentials (I have saw agents creating a bak file with all secrets from a deployed environment) that could be left alone on this mac. The PDF should result on a table of findings, level of severity and also the mitigation possibilities. I currentlu use bitwarden as my password manager and also already pay for their Secrets Manager. I Also have AWS account where we could store SM. I Also have a cloud environmnt that could be used. Lets consider always the most secure approach. One thing you need to consider when proposing enforce security: I have tens of terminals running on myu machine runnin claude/codex among other that do autonomous development and require api keys to work, authenticated CLI like gh for example. I cant bkock these processes to move forward by asking password every single time since this would lead to hundresds of request on a day. So we need the max security possible without break the harness autonomy."

@Test func realClaudeCodeSampleJoinsToParagraph() {
    #expect(TerminalCopyRepair.repair(realSample) == realSampleRepaired)
}

@Test func wrappedParagraphIsRejoined() {
    let full = String(repeating: "abcdefghij", count: 6)
    let continuation = String(repeating: "k", count: 50)
    let input = full + "\n  " + continuation + "    "
    #expect(TerminalCopyRepair.repair(input) == full + continuation)
}

@Test func raggedWidthLinesAreRejoined() {
    let width = 81
    let first = "  " + String(repeating: "aa ", count: 26) + "end"
    let second = "  " + String(repeating: "bb ", count: 25) + "fin"
    let third = "  finish last"
    let input = [first, second, third].joined(separator: "\n")
    let expected = [
        String(first.dropFirst(2)),
        String(second.dropFirst(2)),
        "finish last"
    ].joined(separator: " ")
    _ = width
    #expect(TerminalCopyRepair.repair(input) == expected)
}

@Test func quoteBarLinesAreStrippedAndRejoined() {
    let first = "▎ " + String(repeating: "ab ", count: 26) + "end"
    let second = "▎ " + String(repeating: "cd ", count: 25) + "end"
    let third = "▎ end"
    let input = [first, second, third].joined(separator: "\n")
    let expected = [
        String(first.dropFirst(2)),
        String(second.dropFirst(2)),
        "end"
    ].joined(separator: " ")
    #expect(TerminalCopyRepair.repair(input) == expected)
}

@Test func codeHeredocIsNotJoined() {
    let input = [
        "  cat <<'EOF' > run.sh",
        "  echo \"one\"",
        "  echo \"two\"",
        "  EOF"
    ].joined(separator: "\n")
    let repaired = TerminalCopyRepair.repair(input)
    #expect(repaired == "cat <<'EOF' > run.sh\necho \"one\"\necho \"two\"\nEOF")
}

@Test func unindentedHeredocIsUntouched() {
    let input = "cat <<'EOF' > run.sh\necho \"one\"\necho \"two\"\nEOF"
    #expect(TerminalCopyRepair.repair(input) == nil)
}

@Test func shortListIsUntouched() {
    let input = "- apples\n- bananas\n- cherries"
    #expect(TerminalCopyRepair.repair(input) == nil)
}

@Test func blankLinesArePreserved() {
    let firstLine = Array(repeating: "abcd", count: 12).joined(separator: " ")
    let shortLine = String(repeating: "z", count: 45)
    let input = firstLine + "\n  continuation\n\n  " + shortLine
    let repaired = TerminalCopyRepair.repair(input)
    #expect(repaired == firstLine + " continuation\n\n" + shortLine)
}

@Test func trailingPaddingIsStripped() {
    let input = "  hello   \n  world  "
    #expect(TerminalCopyRepair.repair(input) == "hello\nworld")
}

@Test func hugeInputIsSkipped() {
    let input = String(repeating: "a", count: 300_000)
    #expect(TerminalCopyRepair.repair(input) == nil)
}

@Test func textWithoutWrapsReturnsNil() {
    #expect(TerminalCopyRepair.repair("hello\nworld\nagain") == nil)
    #expect(TerminalCopyRepair.repair("") == nil)
}
