-- BEFAS fon ana tablosu
CREATE TABLE IF NOT EXISTS funds (
  code TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  company_name TEXT NOT NULL,
  category TEXT NOT NULL,
  risk_value SMALLINT CHECK (risk_value BETWEEN 1 AND 7),
  sell_valor_days SMALLINT NOT NULL DEFAULT 1,
  buy_valor_days SMALLINT NOT NULL DEFAULT 1,
  management_fee_pct NUMERIC(5,2),
  is_befas_open BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Günlük fon birim fiyatları ve metrikler
CREATE TABLE IF NOT EXISTS fund_prices (
  fund_code TEXT NOT NULL REFERENCES funds(code) ON DELETE CASCADE,
  price_date DATE NOT NULL,
  unit_price NUMERIC(18,6) NOT NULL,
  investor_count INTEGER,
  total_value NUMERIC(20,2),
  ret_30d_pct NUMERIC(8,2),
  ret_90d_pct NUMERIC(8,2),
  ret_365d_pct NUMERIC(8,2),
  category_rank_pct NUMERIC(5,2),
  PRIMARY KEY (fund_code, price_date)
);

CREATE INDEX IF NOT EXISTS idx_fund_prices_date ON fund_prices (price_date DESC);

-- Karşılaştırma endeksleri
CREATE TABLE IF NOT EXISTS benchmarks (
  symbol TEXT NOT NULL,
  price_date DATE NOT NULL,
  index_value NUMERIC(18,6) NOT NULL,
  PRIMARY KEY (symbol, price_date)
);

-- Kullanıcı profili ve yıllık 12-hak bütçesi
CREATE TABLE IF NOT EXISTS user_profiles (
  id UUID PRIMARY KEY,
  annual_rights_limit SMALLINT NOT NULL DEFAULT 12,
  used_rights_current_year SMALLINT NOT NULL DEFAULT 0,
  rights_year SMALLINT NOT NULL DEFAULT EXTRACT(YEAR FROM NOW()),
  own_balance_try NUMERIC(18,2) NOT NULL DEFAULT 0,
  own_principal_try NUMERIC(18,2) NOT NULL DEFAULT 0,
  state_contrib_try NUMERIC(18,2) NOT NULL DEFAULT 0,
  fcm_token TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Kullanıcı portföy dağılımı
CREATE TABLE IF NOT EXISTS user_portfolio_items (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES user_profiles(id) ON DELETE CASCADE,
  fund_code TEXT NOT NULL REFERENCES funds(code),
  weight_pct NUMERIC(5,2) NOT NULL CHECK (weight_pct > 0 AND weight_pct <= 100),
  shares NUMERIC(18,6),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (user_id, fund_code)
);

-- Değişiklik geçmişi
CREATE TABLE IF NOT EXISTS switch_logs (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES user_profiles(id) ON DELETE CASCADE,
  from_fund_code TEXT NOT NULL REFERENCES funds(code),
  to_fund_code TEXT NOT NULL REFERENCES funds(code),
  moved_weight_pct NUMERIC(5,2) NOT NULL,
  estimated_valor_gap_days SMALLINT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Koşullu alarm kuralları
CREATE TABLE IF NOT EXISTS alert_rules (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES user_profiles(id) ON DELETE CASCADE,
  fund_code TEXT NOT NULL REFERENCES funds(code),
  condition_type TEXT NOT NULL CHECK (condition_type IN ('rise_30d', 'drop_30d', 'rank_outside')),
  threshold_value NUMERIC(6,2) NOT NULL,
  require_min_rights SMALLINT NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  last_triggered_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Supabase RLS Politikaları (auth.uid() aktifken kullanılır)
ALTER TABLE user_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE user_portfolio_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE switch_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE alert_rules ENABLE ROW LEVEL SECURITY;

CREATE POLICY "user_profiles_own" ON user_profiles FOR ALL USING (auth.uid() = id);
CREATE POLICY "portfolio_own" ON user_portfolio_items FOR ALL USING (auth.uid() = user_id);
CREATE POLICY "switch_logs_own" ON switch_logs FOR ALL USING (auth.uid() = user_id);
CREATE POLICY "alerts_own" ON alert_rules FOR ALL USING (auth.uid() = user_id);
