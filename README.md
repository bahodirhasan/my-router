# My Router

**O'zbekcha** | [English](README.en.md)

### ⬇️ Mac: [My-Router.zip](https://github.com/bahodirhasan/my-router/releases/latest/download/My-Router.zip)

*macOS uchun tayyor dastur. Yuklab oling → oching → Applications papkasiga ko'chiring → birinchi marta o'ng tugma → Ochish (Open).*

### ⬇️ Windows: [My-Router-Windows.exe](https://github.com/bahodirhasan/my-router/releases/download/windows-v0.6.0/My-Router-Windows.exe)

*Yuklab oling → oching → “O'rnatilsinmi?” savoliga rozi bo'ling. Windows ogohlantirsa: More info → Run anyway. Faqat EG8145V5 routerida sinalgan. Batafsil: [windows/README.md](windows/README.md).*

Uydagi **Huawei ONT routerni** (EG8145V5, HG8245 oilasi — optika/GPON orqali internet beradigan routerlar) Mac'dan boshqarish uchun dastur. Router saytiga kirmasdan hammasi bitta oynada.

*A macOS app to manage a home Huawei ONT router (EG8145V5 / HG8245 family). Interface in Uzbek and English.*

![Widgetlar](docs/screenshots/tiles-m.png)

## Yuklab olish (Mac)

1. [**Releases**](../../releases/latest) bo'limidan `My-Router.zip` ni yuklab oling va oching.
2. `My Router.app` ni **Applications** (Dasturlar) papkasiga ko'chiring.
3. Birinchi marta: dastur belgisini **o'ng tugma → Ochish (Open)** bilan oching. Dastur Apple tomonidan imzolanmagan, shuning uchun macOS bir marta so'raydi. Agar ochilmasa: **System Settings → Privacy & Security → Open Anyway**.

Talablar: macOS 14 (Sonoma) yoki yangisi. Apple Silicon va Intel Mac'larda ishlaydi.

## Imkoniyatlar (Mac)

- **Holat** — internet bor-yo'qligi (banner rangidan bilinadi), nechta qurilma ulangani, internet qancha vaqt uzilmay ishlagani, optik signal va harorat.
- **Qurilmalar** — kim ulangan, qachondan beri; oflayn qurilmalar oxirgi marta qachon ko'ringani. Qurilmani **qayta nomlash** (nom routerning o'zida saqlanadi) va **Saralanganlar** ro'yxati.
- **Bloklash** — bitta yoki bir nechta qurilmani bir bosishda bloklash va qayta ochish.
- **Wi-Fi** — tarmoq nomi, parol, QR-kod (telefon kamerasi bilan ulanish), kanal, signal kuchi.
- **Mehmon Wi-Fi** — alohida tarmoq yaratish: mehmonlar uy parolingizni bilmaydi.
- **Bir nechta router** — boshqa routerlarni qo'shish va ular orasida almashish.
- **Ish stoli widgetlari** — 3 xil uslub (Gradient kartalar, Katta raqam, Halqalar), kichik va o'rta o'lcham. Ish stolida o'ng tugma → *Widgetlarni tahrirlash* → *My Router*.

Parol faqat shu Mac'ning **Keychain**'ida saqlanadi va faqat routerga yuboriladi.

## Manbadan yig'ish

Xcode o'rnatilgan bo'lishi kerak (widget Xcode toolchain bilan yig'iladi).

```bash
./build.sh
```

Natija: `My Router.app`. Tuzilma:

| Papka | Nima bor |
|---|---|
| `Sources/RouterBoshqaruv` | Ilova (SwiftUI): router bilan aloqa `RouterClient.swift`, ekranlar `Views.swift` |
| `Widget` | WidgetKit kengaytmasi |
| `icon` | Ilova belgisi va uni chizadigan skript |
| `tools` | Router API'sini o'rganish uchun Python yordamchilari |
| `windows` | Windows versiyasi (Rust), o'z README fayli bilan |
| `docs` | Foydalanuvchi uchun qo'llanma va widget rasmlari |

> `tools/dump_pages.py` router sahifalarini `dump/` papkasiga yozadi. Ularda Wi-Fi paroli va seriya raqami bo'ladi — `dump/` `.gitignore`da, uni hech qachon yuklamang.

## Litsenziya

[MIT](LICENSE) © 2026 Bahodir Hasanov
