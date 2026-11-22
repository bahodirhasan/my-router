"""Huawei EG8145V5 router bilan ishlash uchun klient (faqat standart kutubxona)."""
import base64
import re
import urllib.parse
import urllib.request

DEFAULT_HOST = "192.168.100.1"


class LoginError(Exception):
    pass


class RouterClient:
    def __init__(self, host=DEFAULT_HOST, timeout=10):
        self.base = f"http://{host}"
        self.timeout = timeout
        self.cookie = "body:Language:english:id=-1"
        self.opener = urllib.request.build_opener(urllib.request.HTTPHandler())

    # --- past darajadagi so'rovlar -------------------------------------
    def _request(self, path, data=None, method=None):
        url = path if path.startswith("http") else self.base + "/" + path.lstrip("/")
        body = None
        if data is not None:
            body = urllib.parse.urlencode(data).encode()
        req = urllib.request.Request(url, data=body, method=method or ("POST" if data is not None else "GET"))
        req.add_header("Cookie", "Cookie=" + self.cookie)
        req.add_header("Referer", self.base + "/index.asp")
        if body is not None:
            req.add_header("Content-Type", "application/x-www-form-urlencoded")
        with self.opener.open(req, timeout=self.timeout) as resp:
            for header in resp.headers.get_all("Set-Cookie") or []:
                m = re.match(r"\s*Cookie=([^;]*)", header)
                if m:
                    self.cookie = m.group(1)
            raw = resp.read()
        return raw.decode("utf-8", errors="replace").lstrip("﻿")

    def get(self, path):
        return self._request(path)

    def post(self, path, data=None):
        return self._request(path, data=data or {}, method="POST")

    # --- sessiya --------------------------------------------------------
    def token(self):
        """Har bir o'zgartiruvchi so'rov uchun bir martalik token."""
        return self.post("/asp/GetRandCount.asp").strip()

    def login(self, username, password):
        tok = self.token()
        self.cookie = "body:Language:english:id=-1"
        self.post("/login.cgi", {
            "UserName": username,
            "PassWord": base64.b64encode(password.encode()).decode(),
            "Language": "english",
            "x.X_HW_Token": tok,
        })
        if "sid=" not in self.cookie:
            raise LoginError("Login muvaffaqiyatsiz: foydalanuvchi nomi yoki parol xato, yoki boshqa sessiya ochiq.")
        page = self.get("/index.asp")
        if "txt_Password" in page and "LoginSubmit" in page:
            raise LoginError("Login qabul qilinmadi.")
        return True

    def logout(self):
        try:
            self.post("/logout.cgi?RequestFile=html/logout.html", {"x.X_HW_Token": self.token()})
        except Exception:
            pass

    def menu(self):
        t = self.post("/asp/getMenuArray.asp")
        return re.findall(r'name\s*:\s*"([^"]*)"[^}]*?url\s*:\s*"([^"]*)"', t)
