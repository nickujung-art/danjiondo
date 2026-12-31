-- Security Advisor 경고 정리 (2026-12-31)
--
-- Supabase 주간 security advisor 메일이 12-22·12-29 두 번 왔다. 메일은 「Critical:
-- Table publicly accessible」이라 적었지만, RLS 가 꺼진 테이블은 `public.spatial_ref_sys`
-- 하나이고 그것은 PostGIS 확장이 만든 좌표계 참조표다 — 우리 데이터가 아니고 확장 소유라
-- RLS 를 켤 권한도 없다. 그 항목은 손대지 않는다(아래 「고치지 않은 것」 참고).
--
-- 실제로 고칠 값어치가 있는 것만 담았다. advisor 가 지적한 항목 가운데 **공개 기능으로
-- 의도된 것**과 **확장 소유**는 건드리지 않는다 — 일괄로 닫으면 사이트가 망가진다.

-- ─────────────────────────────────────────────────────────────────────────────
-- ① add_activity_points — REST 노출을 회수한다
--
-- 🔴 지금 `PUBLIC` 에 EXECUTE 가 있다(명시 GRANT). 함수가 첫 줄에서
--    `auth.uid() IS NULL` 이면 예외를 던지므로 **익명은 못 부르지만**, 그 뒤에
--    `auth.uid() <> p_user_id` 를 보지 않는다. 즉 **로그인한 사용자가 아무 계정에
--    임의 포인트를 넣어 member_tier 를 diamond 까지 올릴 수 있다.**
--
--    바로 옆 `award_daily_login_points` 는 같은 함정을 주석까지 달고 막는다
--    (「인자를 그대로 믿으면 남의 계정에 적립할 수 있다」). 이쪽만 빠졌다.
--
-- ⚠ 본인 확인을 본문에 넣는 대신 EXECUTE 를 회수한 이유: **클라이언트 코드가 이
--   함수를 직접 부르지 않는다.** 호출 경로는 트리거 하나뿐이다.
--
--      favorites_award_points (트리거)
--        → award_favorite_points()   SECURITY DEFINER, owner = postgres
--          → add_activity_points(NEW.user_id, 5, 'favorite')
--
--   트리거 함수가 postgres 소유의 SECURITY DEFINER 라 **EXECUTE 를 회수해도 그 경로는
--   그대로 돈다.** 본문에 본인 확인을 넣는 쪽은 오히려 이 트리거를 깨뜨릴 수 있다
--   (서버가 제3자에게 포인트를 줄 길을 남겨야 할 때가 온다면 service_role 로 부른다).
REVOKE EXECUTE ON FUNCTION public.add_activity_points(uuid, integer, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.add_activity_points(uuid, integer, text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.add_activity_points(uuid, integer, text) FROM authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- ② db_size_bytes — 내부 지표다. 익명에 열어 둘 이유가 없다
--
-- 쓰는 곳은 `scripts/busan-status.ts` 하나이고 **SUPABASE_SERVICE_ROLE_KEY 로**
-- 접속한다(그 파일 379행). service_role 은 회수의 영향을 받지 않으므로 그 스크립트는
-- 그대로 돈다.
REVOKE EXECUTE ON FUNCTION public.db_size_bytes() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.db_size_bytes() FROM anon;
REVOKE EXECUTE ON FUNCTION public.db_size_bytes() FROM authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- ③ complex_canonical_jibun_collisions — SECURITY DEFINER 뷰를 INVOKER 로
--
-- 지번 충돌 진단용 뷰다. 지금 grants 가 아무에게도 없어 실제 노출은 없지만, 뷰가
-- 생성자 권한으로 도는 상태가 남아 있으면 나중에 누군가 SELECT 를 열어 주는 순간
-- RLS 를 건너뛴다. 지금 바꿔 두면 그때 저절로 안전하다.
ALTER VIEW public.complex_canonical_jibun_collisions SET (security_invoker = true);

-- ─────────────────────────────────────────────────────────────────────────────
-- ④ search_path 미설정 함수 31개
--
-- search_path 가 호출자 설정을 따르면, 스키마를 만들 수 있는 사용자가 같은 이름의
-- 테이블·함수를 앞에 놓아 함수 본문이 그쪽을 보게 만들 수 있다(SECURITY DEFINER 와
-- 겹치면 권한 상승이 된다).
--
-- ⚠ `SET search_path TO ''` 가 아니라 `public, pg_temp` 를 쓴다. 빈 값으로 두면 본문의
--   모든 참조에 스키마 수식이 필요해 **31개 함수의 본문을 전부 고쳐야 하고**, 하나라도
--   빠뜨리면 런타임에 깨진다. `ALTER FUNCTION ... SET` 은 **본문을 건드리지 않으므로**
--   회귀 위험이 없다. pg_trgm·postgis 가 public 에 설치돼 있어 public 하나로 족하다.
--
-- ⚠ PostGIS 가 소유한 함수(`st_*` 등)는 목록에서 빠져 있다 — pg_depend 의 확장 의존
--   (deptype='e')으로 걸렀다. 확장 소유 객체를 고치면 확장 업그레이드가 깨진다.
ALTER FUNCTION public.auto_assign_area_type() SET search_path = public, pg_temp;
ALTER FUNCTION public.complex_is_matchable(p_id uuid, p_status complex_status, p_successor_id uuid, p_excluded uuid[]) SET search_path = public, pg_temp;
ALTER FUNCTION public.complex_monthly_prices(p_complex_id uuid, p_deal_type text, p_months integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.complex_transactions_for_chart(p_complex_id uuid, p_deal_type text, p_months integer, p_area_m2 numeric) SET search_path = public, pg_temp;
ALTER FUNCTION public.compute_gap_stats(p_window_months integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.compute_predictions(p_complex_id uuid, p_area_bucket text, p_months integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.find_nearby_similar_complexes(p_lat double precision, p_lng double precision, p_name_normalized text, p_exclude_kapt_code text, p_radius_m double precision, p_similarity_threshold real) SET search_path = public, pg_temp;
ALTER FUNCTION public.get_complex_commentary_batch_inputs(p_area_bucket text, p_stale_days integer, p_limit integer, p_offset integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.get_complex_review_avg(p_complex_id uuid) SET search_path = public, pg_temp;
ALTER FUNCTION public.get_quadrant_data(p_sgg_code text) SET search_path = public, pg_temp;
ALTER FUNCTION public.get_quadrant_data(p_si text, p_gu text) SET search_path = public, pg_temp;
ALTER FUNCTION public.hagwon_score_percentile(target_score integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.hagwon_score_percentile_by_si(target_score integer, p_si text) SET search_path = public, pg_temp;
ALTER FUNCTION public.invest_prediction_ranking(p_sgg_code text, p_area_bucket text, p_max_mape real, p_limit integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.invest_price_history(p_complex_id uuid, p_deal_type text, p_months integer, p_area_bucket text) SET search_path = public, pg_temp;
ALTER FUNCTION public.invest_regional_jeonse_ratio(p_sgg_code text, p_area_bucket text, p_months integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.invest_regional_prediction_summary(p_area_bucket text) SET search_path = public, pg_temp;
ALTER FUNCTION public.invest_regional_prediction_timeseries(p_sgg_code text, p_area_bucket text, p_max_mape real) SET search_path = public, pg_temp;
ALTER FUNCTION public.invest_regional_price_history(p_sgg_code text, p_months integer, p_area_bucket text) SET search_path = public, pg_temp;
ALTER FUNCTION public.link_transactions_batch(p_limit integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.match_complex_by_admin(p_sgg_code text, p_name_normalized text, p_min_similarity numeric, p_umd_nm text, p_jibun text) SET search_path = public, pg_temp;
ALTER FUNCTION public.match_complex_by_coord(p_lng double precision, p_lat double precision, p_name_normalized text, p_max_dist_m integer, p_min_similarity numeric) SET search_path = public, pg_temp;
ALTER FUNCTION public.name_normalize_sql(raw text) SET search_path = public, pg_temp;
ALTER FUNCTION public.nearby_complex_price_compare(p_complex_id uuid, p_radius_m numeric, p_months integer, p_limit integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.recommend_hagwon_candidates(p_home_lat double precision, p_home_lng double precision, p_school_lat double precision, p_school_lng double precision, p_age_group text, p_subject text, p_limit integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.recommend_hagwons(p_lat double precision, p_lng double precision, p_age_group text, p_subjects text[], p_fee_tiers text[], p_limit integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.school_district_avg_price(p_school_name text, p_months integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.school_quality_percentile_by_si(p_metric text, p_target_value numeric, p_si text) SET search_path = public, pg_temp;
ALTER FUNCTION public.school_ranking(p_si text, p_school_type text, p_metric text) SET search_path = public, pg_temp;
ALTER FUNCTION public.search_complexes(p_query text, p_sgg_codes text[], p_limit integer) SET search_path = public, pg_temp;
ALTER FUNCTION public.set_updated_at() SET search_path = public, pg_temp;

-- ─────────────────────────────────────────────────────────────────────────────
-- ⑤ subscribers — 의도를 기록만 한다. 정책을 넣지 않는다
--
-- advisor 가 `rls_enabled_no_policy` 로 INFO 를 띄운다(RLS 는 켰는데 정책이 없다).
-- 이 표에는 email 이 들어 있다.
--
-- ⚠⚠ **정책을 추가하지 않는 것이 맞다.** anon·authenticated 에 GRANT 자체가 없어
--    이중으로 막혀 있고, **지금이 가장 안전한 상태**다. 경고를 없애려고 정책을 넣으면
--    그 순간 열린다 — 경고를 끄는 것과 안전해지는 것은 다르다. 이 표는 service_role
--    (서버 액션·배치)로만 접근한다.
COMMENT ON TABLE public.subscribers IS
  '구독자 이메일. service_role 전용 — anon/authenticated 에 GRANT 도 RLS 정책도 두지 않는다. '
  'advisor 의 rls_enabled_no_policy INFO 는 의도된 상태다(2026-12-31).';

-- ─────────────────────────────────────────────────────────────────────────────
-- 고치지 않은 것과 그 이유
--
-- · `public.spatial_ref_sys` RLS 미적용 (advisor: ERROR, 메일: Critical)
--     PostGIS 확장 소유 테이블이고 우리 데이터가 아니다(좌표계 참조표). 확장 소유라
--     ALTER TABLE ... ENABLE ROW LEVEL SECURITY 권한이 없다. PostGIS 를 쓰는 모든
--     Supabase 프로젝트에 뜨는 알려진 오탐이다.
--
-- · pg_trgm·postgis 가 public 스키마에 설치됨 (advisor: WARN)
--     옮기려면 확장을 재설치해야 하고, 그 사이 인덱스·함수 참조가 전부 깨진다.
--     위험 대비 이득이 맞지 않는다.
--
-- · 익명이 부를 수 있는 SECURITY DEFINER 함수 가운데 아래는 **공개 기능으로 의도된
--   것**이라 그대로 둔다. 닫으면 비로그인 방문자에게 사이트가 망가진다.
--     increment_view_count     비로그인 방문자가 조회수를 올린다
--     record_ad_event          비로그인 방문자의 광고 노출·클릭을 기록한다
--                              (event_type 허용목록 · ip_hash 검증 · 캠페인 소속 확인 ·
--                               존재 여부 오라클 방지까지 본문에 들어 있다)
--     get_recent_complex_sales · get_schools_for_point · get_hagwon_grade ·
--     check_gps_proximity      공개 조회·판정
--   ⚠ increment_view_count 은 호출 제한이 없어 조회수를 부풀릴 수 있다. 그건 권한이
--     아니라 레이트 리밋으로 풀 문제이므로 여기서 다루지 않는다.
--
-- · award_daily_login_points (authenticated)
--     `auth.uid() <> p_user_id` 를 본문에서 검사한다. 클라이언트가
--     `src/actions/daily-login.ts` 에서 사용자 세션으로 부르므로 권한이 필요하다.
--
-- · auth_leaked_password_protection (advisor: WARN)
--     대시보드 설정이라 마이그레이션으로 바꿀 수 없다. Authentication → Policies 에서
--     사람이 켠다.
