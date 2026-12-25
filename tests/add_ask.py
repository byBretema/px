"""add_ask.py <cwd> <answer>... -- <cmd>...: runs cmd on a pseudoterminal (ConPTY
on Windows, through pywinpty), giving an answer to each of its questions, in
order: text, or keys (down, space), then Enter. Prints what cmd wrote."""
import os
import queue
import re
import sys
import threading

args = sys.argv[1:]
split = args.index("--")
cwd, *answers = args[:split]
cmd = args[split + 1:]
KEYS = {"down": "\x1b[B", "up": "\x1b[A", "space": " ", "enter": ""}
QUESTION = re.compile(r"Enter\)|\[Y/n\]|\[y/N\]|accept>")

if sys.platform == "win32":
    from winpty import PtyProcess
    # Wide: no line wraps.
    child = PtyProcess.spawn(cmd, cwd=cwd, dimensions=(50, 250))
    read, enter = child.read, "\r"

    def write(text):
        child.write(text)

    def finish(kill=False):
        if kill:
            child.terminate(force=True)
        return child.wait()
else:
    import codecs
    import pty
    import signal
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(cwd)
        os.environ.setdefault("TERM", "xterm")
        os.execvp(cmd[0], cmd)
    decode, enter = codecs.getincrementaldecoder("utf-8")().decode, "\n"

    def read():
        try:
            data = os.read(fd, 4096)
        except OSError:  # Linux: the other end closed
            data = b""
        if not data:
            raise EOFError
        return decode(data)

    def write(text):
        os.write(fd, text.encode())

    def finish(kill=False):
        if kill:
            os.kill(pid, signal.SIGKILL)
        return os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])


def pump(into):
    try:
        while True:
            into.put(read())
    except EOFError:
        into.put(None)


def plain(text):
    """text without escape sequences; ConPTY writes spaces as cursor moves."""
    text = re.sub(r"\x1b\[(\d*)C", lambda m: " " * int(m[1] or 1), text)
    return re.sub(r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b[=>]", "", text)


chunks = queue.Queue()
threading.Thread(target=pump, args=[chunks], daemon=True).start()
out, asked = "", 0
while True:
    try:
        chunk = chunks.get(timeout=60)
    except queue.Empty:  # a question with no answer
        finish(kill=True)
        sys.exit(f"{plain(out)}\nstill waiting after {asked} answers; as written:\n{out!r}")
    if chunk is None:
        break
    out += chunk
    if asked < min(len(QUESTION.findall(plain(out))), len(answers)):
        words = answers[asked].split()
        asked += 1
        write("".join(KEYS.get(w, w) for w in words) + enter)
sys.stdout.reconfigure(encoding="utf-8")
print(plain(out))
if asked < len(answers):
    sys.exit(f"{asked} questions, {len(answers)} answers")
sys.exit(finish())
