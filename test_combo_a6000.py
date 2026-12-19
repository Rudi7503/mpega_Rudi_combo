import os, re, subprocess, time

AMIGA_TOOL = r"D:\programmier_ordner\my_crossdev\Tools\amiga_tool.py"
RELAY = r"C:\Users\Papa\Documents\Codex\a6000-relay.py"
PROJ = r"D:\programmier_ordner\Apollocrossdev_windows\mpega_rudi_combo"
MP3_FILE = os.path.join(PROJ, "test_mp3.mp3")
AAC_FILE = r"D:\Downloads\sample-12s.aac"
OPUS_FILE = r"D:\programmier_ordner\Apollocrossdev_windows\opus_decoder\bench_test.opus"
AC3_20_FILE = r"D:\programmier_ordner\Apollocrossdev_windows\ac3_decoder\test_2.0.ac3"
AC3_51_FILE = r"D:\programmier_ordner\Apollocrossdev_windows\ac3_decoder\test_5.1.ac3"

ENV = os.environ.copy()
ENV["AMIGA_HOST"] = "192.168.178.51"
ENV["AMIGA_PORT"] = "7846"

def load_token():
    if "AMIGA_TOKEN" in ENV:
        return
    p = os.path.expandvars(r"%TEMP%\apollo-a6000-update\mcp\A6000-AmiAgent")
    txt = open(p, "r", encoding="utf-8", errors="ignore").read()
    m = re.search(r'(?im)\bTOKEN\s*(?:=\s*|\s+)(?:"([^"]+)"|(\S+))', txt)
    if not m:
        raise RuntimeError("TOKEN not found")
    ENV["AMIGA_TOKEN"] = m.group(1) or m.group(2)

def amiga(*args, timeout=180):
    return subprocess.check_output(["python", AMIGA_TOOL] + list(args), stderr=subprocess.STDOUT, timeout=timeout, env=ENV).decode("utf-8", errors="replace")

def main():
    load_token()
    print("Powering ON A6000...", flush=True)
    subprocess.run(["python", RELAY, "on"], check=True)
    try:
        print("Waiting for A6000 probe...", flush=True)
        for _ in range(30):
            try:
                out = amiga("probe", timeout=5)
                print("Probe OK:\n" + out.strip(), flush=True)
                break
            except Exception:
                time.sleep(2)
        else:
            raise RuntimeError("A6000 probe timed out")

        print("Uploading mpega.library v2.6, mpega_test_client, and 5 test streams...", flush=True)
        amiga("write", "RAM:mpega.library", os.path.join(PROJ, "mpega.library"), timeout=60)
        amiga("write", "RAM:mpega_test_client", os.path.join(PROJ, "mpega_test_client"), timeout=60)
        amiga("write", "RAM:test_mp3.mp3", MP3_FILE, timeout=60)
        amiga("write", "RAM:sample12.aac", AAC_FILE, timeout=60)
        amiga("write", "RAM:bench_test.opus", OPUS_FILE, timeout=60)
        amiga("write", "RAM:test_2.0.ac3", AC3_20_FILE, timeout=60)
        amiga("write", "RAM:test_5.1.ac3", AC3_51_FILE, timeout=90)

        for label, rpath in [
            ("MP3 (test_mp3.mp3)", "RAM:test_mp3.mp3"),
            ("AAC (sample12.aac)", "RAM:sample12.aac"),
            ("Opus (bench_test.opus)", "RAM:bench_test.opus"),
            ("Opus Seek 20000ms (bench_test.opus)", "RAM:bench_test.opus 20000"),
            ("AC-3 2.0 (test_2.0.ac3)", "RAM:test_2.0.ac3"),
            ("AC-3 5.1 -> 2.0 (test_5.1.ac3)", "RAM:test_5.1.ac3"),
            ("AC-3 5.1 Seek 15000ms (test_5.1.ac3)", "RAM:test_5.1.ac3 15000"),
        ]:
            print(f"\n=== Testing {label} ===", flush=True)
            out = amiga("shell", f"RAM:mpega_test_client RAM:mpega.library {rpath}", timeout=120)
            print(out.strip(), flush=True)
    finally:
        for fn in ["RAM:mpega.library", "RAM:mpega_test_client", "RAM:test_mp3.mp3", "RAM:sample12.aac", "RAM:bench_test.opus", "RAM:test_2.0.ac3", "RAM:test_5.1.ac3"]:
            try: amiga("shell", f"Delete {fn} QUIET", timeout=10)
            except Exception: pass
        print("Powering OFF A6000...", flush=True)
        subprocess.run(["python", RELAY, "off"], check=False)

if __name__ == "__main__":
    main()
