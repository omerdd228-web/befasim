# Befasım — Sıfır Kurulum Bulut Paketi (GitHub + Supabase + Render)

Bilgisayarınıza Python, Flutter veya Android Studio kurmadan yalnızca tarayıcı üzerinden kurulum yapabilirsiniz.

## 1. Supabase (Veritabanı)
1. [supabase.com](https://supabase.com) → ücretsiz proje oluşturun.
2. **SQL Editor → New Query** açın, `backend/db/schema.sql` içeriğini yapıştırıp **Run** deyin.
3. **Project Settings → Database → Connection string (URI)** adresini kopyalayın.

## 2. GitHub Deposu
1. GitHub'da yeni bir depo oluşturun (ör. `befasim`).
2. Bu klasörün tüm içeriğini (`.github/`, `backend/`, `mobile/`, `render.yaml`) depoya yükleyin.
3. **Settings → Secrets and variables → Actions** altına şu gizli değişkenleri ekleyin:
   - `DATABASE_URL` → Supabase URI adresi
   - `API_URL` → Render kurulduktan sonra alacağınız canlı API adresi (ör. `https://befasim-api.onrender.com`)

## 3. Render (Backend — FastAPI)
1. [render.com](https://render.com) → **New → Blueprint** seçin ve GitHub deponuzu bağlayın (`render.yaml` otomatik algılanır).
2. `DATABASE_URL` alanına Supabase URI adresinizi yapıştırıp yayınlayın.
3. Oluşan `https://...onrender.com` adresini GitHub'daki `API_URL` secret'ına ekleyin.

## 4. Ücretsiz APK İndirme
GitHub'da **Actions → Build Android APK → Run workflow** butonuna basın (veya her `main` push'unda otomatik çalışır). İşlem bitince **Artifacts → befasim-release-apk** dosyasını indirip telefonunuza kurun.

## 5. Günlük BEFAS Veri Senkronizasyonu
`.github/workflows/befas-sync.yml` iş günleri 19:30'da (`Europe/Istanbul`) `backend/app/ingest_befas.py` dosyasını otomatik çalıştırır. Kullanmadan önce `ingest_befas.py` içindeki `fetch_daily_befas_rows()` fonksiyonunu resmi/lisanslı BEFAS-TEFAS veri kaynağına bağlayın.
