# FF Iroda – FlottaFuvar irodai mobil app

A sofőrszolgálat irodájának mobilos segédeszköze: fuvarfelvétel, fuvarigények elfogadása, sofőr kiosztása,
útvonal-szerkesztés, irodai jegyzőkönyv, követés. A szerver a fleet-admin-api (`/backend`), csak online működik.
Felhasználók: SERVICE_ADMIN és PLATFORM_ADMIN. Dizájn: a webes admin tokenjei és betűi (Barlow).

- Éles: `hu.flottafuvar.iroda` („FF Iroda”), `config/vps.json`
- Teszt: `hu.flottafuvar.iroda.teszt` („FF Iroda Teszt”), `config/teszt.json`, „TESZT” szalaggal

Kiadás: `fix:`/`feat:` commit a main-en → Android APK a GitHub Release-ben (`release.yml`);
iOS: Actions → „iOS TestFlight” (eles/teszt); teszt app: Actions → „Teszt app” (és minden main push).
