"""Router admin sahifalarini o'rganish uchun diskka saqlaydi.

Faqat .asp sahifalarni o'qiydi (GET/POST). Hech qanday .cgi (o'zgartiruvchi) so'rov yubormaydi.
Ishga tushirish:  python3 dump_pages.py
"""
import getpass
import os
import re
import urllib.parse

from router_client import RouterClient

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "dump")
SKIP = re.compile(r"logout|reboot\.cgi|restore|reset|factory|upgrade", re.I)


def safe_name(path):
    return re.sub(r"[^\w.\-]+", "_", path.strip("/"))[:180]


def main():
    host = "192.168.100.1"
    user = "root"
    pwd = getpass.getpass("Router paroli (yozganda ko'rinmaydi, keyin Enter): ")
    c = RouterClient(host)
    c.login(user, pwd)
    print("Login OK")
    os.makedirs(OUT, exist_ok=True)

    menu = c.menu()
    with open(os.path.join(OUT, "_menu.txt"), "w") as f:
        for name, url in menu:
            f.write(f"{name}\t{url}\n")

    queue = ["/" + u for _, u in menu] + ["/index.asp", "/CustomApp/mainpage.asp"]
    seen = set()
    while queue:
        path = queue.pop(0).split("#")[0]
        key = path.split("?")[0] if not path.endswith(("?2G", "?5G")) else path
        if key in seen or SKIP.search(path) or not re.search(r"\.asp(\?|$)", path):
            continue
        seen.add(key)
        texts = {}
        for method in ("GET", "POST"):
            try:
                texts[method] = c.get(path) if method == "GET" else c.post(path)
            except Exception as e:
                texts[method] = f"ERROR {e}"
        best = max(texts.values(), key=len)
        with open(os.path.join(OUT, safe_name(path)), "w") as f:
            f.write(f"<!-- {path} -->\n" + best)
        print(f"{len(best):>7}  {path}")
        base = urllib.parse.urljoin("http://x", path)
        for ref in re.findall(r"['\"]([\w./\-]+\.asp)(?:\?[^'\"]*)?['\"]", best):
            full = urllib.parse.urlparse(urllib.parse.urljoin(base, ref)).path
            if full not in seen:
                queue.append(full)
    c.logout()
    print(f"\nTayyor: {len(seen)} ta sahifa -> {OUT}")


if __name__ == "__main__":
    main()
