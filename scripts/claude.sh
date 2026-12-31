#!/bin/zsh
# Lets the tutor in Juneth Flashcard answer with the learner's own Claude Code. The app can't start it by itself, as it's
# sandboxed, but macOS lets it run scripts that the learner has put in its Application Scripts folder. Without this one,
# the app doesn't offer Claude. docs/ai.md says how to put it in place.
#
#   claude.sh <model> <the tutor's instructions> <port> [<how much it thinks>]
#   claude.sh models
#
# The second only asks Claude Code which models it has, with their versions and levels. No model is asked anything.
#
# The app sends two lines: a ticket for its tools, which it offers on that port, and what to answer, as JSON. The answer
# comes back as lines of JSON. The app keeps its end open for as long as it wants the answer. Once it closes it, or
# quits, Claude Code is stopped.
#
# What Claude Code may do is set here and not by the app, so the app can't use it to get out of its sandbox.
set -u
umask 077

fail() { print -r -- "{\"type\":\"juneth\",\"error\":\"$1\"}"; exit 1 }

model=${1:-} instructions=${2:-} port=${3:-} effort=${4:-}
if [[ $model != models || $# != 1 ]]; then
    [[ $model == (sonnet|opus) && $port == <1-65535> && $effort == (|low|medium|high|xhigh|max) ]] || fail "bad request"
    IFS= read -r ticket
    [[ $ticket =~ '^[A-Za-z0-9-]+$' ]] || fail "bad request"
fi

for claude in ~/.local/bin/claude /opt/homebrew/bin/claude /usr/local/bin/claude ''; do
    [[ -n $claude && -x $claude ]] && break
done
[[ -n $claude ]] || fail "not installed"

# An empty folder, so there's nothing in it for Claude to go by. The ticket is in a file, as anyone can see how a program was started.
folder=$(mktemp -d) && cd "$folder" || fail "no folder"
if [[ $model == models ]]; then
    unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL ANTHROPIC_PROFILE
    print -r -- '{"type":"control_request","request_id":"models","request":{"subtype":"initialize"}}' |
        "$claude" -p --input-format stream-json --output-format stream-json --verbose --tools '' --strict-mcp-config \
            --restricted --setting-sources '' --disable-slash-commands --no-chrome --no-session-persistence 2> /dev/null
    cd / && rm -rf "$folder"
    exit
fi
print -r -- "{\"mcpServers\":{\"juneth\":{\"type\":\"http\",\"url\":\"http://127.0.0.1:$port/mcp\",\"headers\":{\"Authorization\":\"Bearer $ticket\"}}}}" > tools.json

# Only the learner's own sign-in, never a key that's billed.
unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL ANTHROPIC_PROFILE CLAUDE_CODE_EFFORT_LEVEL
export CLAUDE_CODE_DISABLE_CLAUDE_MDS=1 CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 ENABLE_CLAUDEAI_MCP_SERVERS=false
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1
# All tools are there from the start, and one can take as long as the learner needs to decide on something.
export ENABLE_TOOL_SEARCH=false MCP_TOOL_TIMEOUT=86400000 CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS=0 CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT=0

exec 3<&0
mkfifo message
# It gets one message and then the end, so it answers once and is done.
"$claude" -p --model "$model" ${effort:+--effort=$effort} --system-prompt="$instructions" --max-turns 30 \
    --input-format stream-json --output-format stream-json --include-partial-messages --verbose \
    --tools WebSearch --allowedTools WebSearch 'mcp__juneth__*' --permission-mode dontAsk --permission-prompts none \
    --mcp-config "$folder/tools.json" --strict-mcp-config \
    --restricted --setting-sources '' --disable-slash-commands --no-chrome --no-session-persistence \
    < message 3<&- &
answering=$!

# Passes the message on, then reads until the app closes its end. One after the other, as both read the same pipe.
{ head -n 1 <&3 > message; cat <&3; kill $answering; sleep 3; kill -KILL $answering } > /dev/null 2>&1 &
watching=$!
exec 3<&-

wait $answering
code=$?
pkill -P $watching
kill $watching 2> /dev/null
cd / && rm -rf "$folder"
exit $code
