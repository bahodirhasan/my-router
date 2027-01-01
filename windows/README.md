# My Router — Windows

Uydagi **Huawei EG8145V5** routerni Windows kompyuterdan boshqarish dasturi. Bitta `.exe` fayl, o'rnatish shart emas.

*Manage a home Huawei EG8145V5 router from Windows. One `.exe`, nothing to install. English and Uzbek.*

## Ishga tushirish

1. [My-Router-Windows.exe](https://github.com/bahodirhasan/my-router/releases/download/windows-v0.3.1/My-Router-Windows.exe) faylini yuklab oling.
2. Oching. Dastur imzolanmagan, shuning uchun Windows bir marta ogohlantiradi: **More info → Run anyway**.
3. Routerning login va parolini yozing. Parol Windows Credential Manager'da saqlanadi va faqat routerga yuboriladi.

Talab: 64 bitli Windows 11 yoki WebView2 o'rnatilgan Windows 10.

## Imkoniyatlar

- **Holat:** internet, optik signal, harorat, kabel va Wi-Fi tezligi.
- **Qurilmalar:** kim ulangan, nomini o'zgartirish, bloklash va qayta ochish.
- **Wi-Fi:** nom, parol, QR-kod, kanal, signal kuchi, mehmon tarmog'i.
- Soat yonida belgi va kichik oyna. Til va mavzu Windows'ga ergashadi.

Uy Wi-Fi'sining nomi, paroli, kanali va signal kuchini o'zgartirish hozircha faqat sinov routerida tekshirilgan, haqiqiy routerda hali emas.

## Manbadan yig'ish

```powershell
cargo test
cargo build --release
```

`python dev/preview.py` ekranlarni namuna ma'lumot bilan brauzerda ko'rsatadi.
