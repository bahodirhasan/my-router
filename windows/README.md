# My Router — Windows

Uydagi **Huawei EG8145V5** routerni Windows kompyuterdan boshqarish dasturi. Bitta `.exe` fayl o'zini o'zi o'rnatadi, administrator huquqi kerak emas.

*Manage a home Huawei EG8145V5 router from Windows. One `.exe` that installs itself, no administrator needed. English, Russian and Uzbek.*

## Ishga tushirish

1. [My-Router-Windows.exe](https://github.com/bahodirhasan/my-router/releases/download/windows-v0.7.0/My-Router-Windows.exe) faylini yuklab oling.
2. Oching. Dastur imzolanmagan, shuning uchun Windows bir marta ogohlantiradi: **More info → Run anyway**.
3. “My Router bu kompyuterga o'rnatilsinmi?” savoliga rozi bo'ling. Dastur Start menyusida paydo bo'ladi, yuklab olingan fayl esa endi kerak emas.
4. Routerning login va parolini yozing. Parol Windows Credential Manager'da saqlanadi va faqat routerga yuboriladi.

O'chirish: Windows sozlamalari → Apps → Installed apps → My Router → Uninstall. Saqlangan parollar ham o'chadi.

Talab: 64 bitli Windows 11 yoki WebView2 o'rnatilgan Windows 10.

## Imkoniyatlar

- **Holat:** internet, optik signal, harorat, kabel va Wi-Fi tezligi.
- **Tezlik:** tugma bosilganda yuklab olish, yuborish tezligi va kechikishni o'lchaydi. Buning uchun ochiq [LibreSpeed](https://librespeed.org) serverlaridan foydalanadi, bitta o'lchov bir necha yuz MB sarflashi mumkin.
- **Qurilmalar:** kim ulangan, nomini o'zgartirish, bloklash va qayta ochish.
- **Wi-Fi:** nom, parol, QR-kod, kanal, signal kuchi, mehmon tarmog'i.
- **Parol:** ko'zcha tugmasi, saqlangan parolni Windows PIN kodi bilan ko'rish, unutilganda nima qilish haqida yordam.
- Soat yonida belgi va kichik oyna. Til (o'zbek, rus, ingliz) va mavzu Windows'ga ergashadi.
- **Yangilanish:** dastur GitHub'dagi yangi relizni o'zi topib yuklab oladi, SHA-256 kodini tekshiradi va o'rnatishdan oldin so'raydi.

Dastur haqiqiy EG8145V5 routerida sinalgan: kirish, holatni ko'rish, qurilmani bloklash va qayta ochish, mehmon tarmog'ini yaratish va o'chirish ishlaydi. Uy Wi-Fi'sining nomi, paroli, kanali va signal kuchini o'zgartirish esa hozircha faqat sinov (soxta) routerida tekshirilgan.

## Manbadan yig'ish

```powershell
cargo test
cargo build --release
```

`python dev/preview.py` ekranlarni namuna ma'lumot bilan brauzerda ko'rsatadi.
