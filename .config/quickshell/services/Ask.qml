pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Answers for the launcher's "?": the local LLM server when it's serving a
// model (services/Llm.qml), Claude Code otherwise. Either way the reply
// streams in as it's written, at medium effort like every other client
// (Claude Code's default took ten times as long on a one-line answer).
//
// Both can search the web and read pages, and nothing else: the local model
// runs through pi with only web_search (the local SearXNG) and its MCP tools
// (page fetching, library docs), and Claude Code with only WebSearch and
// WebFetch. Neither gets files, a shell or edits, so a question can't make
// them change anything.
Singleton {
    id: root

    // Who answers a question asked now.
    readonly property string answerer: Llm.state === "ready" ? Llm.served : "Claude"
    property string question: ""
    property string by: ""
    property string answer: ""
    property string error: ""
    property bool busy: false
    // What the answerer is doing before the answer arrives: "thinking",
    // "searching the web", "reading <host>". Empty once text streams in.
    property string activity: ""

    function prompt() {
        return "You answer questions typed into a desktop launcher. Search the web for anything current or that you aren't sure of, and link the pages you used. Be brief: a few sentences or a short list, in Markdown. Today is " + Qt.formatDate(new Date(), "dddd d MMMM yyyy") + ".";
    }

    function ask(q) {
        cancel();
        question = q;
        by = answerer;
        answer = "";
        error = "";
        activity = "";
        busy = true;
        if (by === "Claude") {
            claude.command = ["sh", "-c", "printf '%s' \"$1\" | claude -p --effort medium --output-format stream-json --include-partial-messages --verbose --tools WebSearch,WebFetch --allowedTools WebSearch WebFetch --permission-prompts none --strict-mcp-config --no-session-persistence --append-system-prompt \"$2\"", "sh", q, prompt()];
            claude.running = true;
        } else {
            // pi reads a piped stdin as more prompt, and Process keeps one open.
            local.command = ["sh", "-c", "exec \"$@\" < /dev/null", "sh", "pi", "-p", "--mode", "json", "--no-session", "--tools", "web_search,mcp__*", "--model", "vllm/" + by, "--thinking", "medium", "--system-prompt", prompt(), q];
            local.running = true;
        }
    }

    function cancel() {
        for (const p of [local, claude]) {
            if (p.running) {
                p.dropped = true;
                p.running = false;
            }
        }
        busy = false;
        activity = "";
    }

    function reset() {
        cancel();
        question = "";
        answer = "";
        error = "";
    }

    function host(url) {
        const m = /^[a-z]+:\/\/([^\/:]+)/i.exec(url ?? "");
        return m ? m[1].replace(/^www\./, "") : "a page";
    }

    // Text written before a tool call is narration ("Let me search"), so a
    // tool call clears it; the answer is what comes after the last one.
    function usingTool(name, args) {
        answer = "";
        if (/search/i.test(name))
            activity = "searching the web";
        else if (/fetch/i.test(name))
            activity = "reading " + host(args?.url);
        else
            activity = "reading the docs";
    }

    // pi's JSON events, one per line.
    Process {
        id: local

        // Killed by cancel(), so its exit says nothing about the next run.
        property bool dropped: false

        workingDirectory: Quickshell.env("HOME")
        stdout: SplitParser {
            onRead: line => {
                let e;
                try {
                    e = JSON.parse(line);
                } catch (err) {
                    return;
                }
                if (e.type === "message_update") {
                    const m = e.assistantMessageEvent ?? {};
                    if (m.type === "text_delta") {
                        root.answer += m.delta;
                        root.activity = "";
                    } else if (m.type === "thinking_start" && root.answer === "") {
                        root.activity = "thinking";
                    }
                } else if (e.type === "tool_execution_start") {
                    root.usingTool(e.toolName, e.args);
                } else if (e.type === "agent_end") {
                    const last = (e.messages ?? []).filter(m => m.role === "assistant").pop();
                    if (last?.stopReason === "error")
                        root.error = last.errorMessage || "The local model reported an error";
                    else if (last)
                        root.answer = (last.content ?? []).filter(p => p.type === "text").map(p => p.text).join("") || root.answer;
                }
            }
        }
        onExited: code => {
            if (dropped) {
                dropped = false;
                return;
            }
            if (code !== 0 && root.answer === "" && root.error === "")
                root.error = "pi exited with " + code + ". Is the local server still up?";
            root.busy = false;
            root.activity = "";
        }
    }

    // stream-json with partial messages: text arrives as text_delta events,
    // and a final "result" carries the whole answer and says whether it
    // worked.
    Process {
        id: claude

        property bool dropped: false

        workingDirectory: Quickshell.env("HOME")
        stdout: SplitParser {
            onRead: line => {
                let m;
                try {
                    m = JSON.parse(line);
                } catch (e) {
                    return;
                }
                const ev = m.type === "stream_event" ? m.event : null;
                if (ev?.type === "content_block_start" && /tool_use$/.test(ev.content_block?.type ?? "")) {
                    root.usingTool(ev.content_block.name ?? "", null);
                } else if (ev?.delta?.type === "text_delta") {
                    root.answer += ev.delta.text;
                    root.activity = "";
                } else if (ev?.delta?.type === "thinking_delta" && root.answer === "") {
                    root.activity = "thinking";
                } else if (m.type === "result") {
                    if (m.is_error)
                        root.error = m.result || "Claude Code reported an error";
                    else if (m.result)
                        root.answer = m.result;
                }
            }
        }
        onExited: code => {
            if (dropped) {
                dropped = false;
                return;
            }
            if (code !== 0 && root.answer === "" && root.error === "")
                root.error = "Claude Code exited with " + code;
            root.busy = false;
            root.activity = "";
        }
    }
}
