# crawl-presale-news 정기 실행 중단 — 2026-12-01

**결정**: 대표 (ax-sub 분양 뉴스 판단일 2026-11-09 판정, 3주 지연 처리)
**조치**: `.github/workflows/crawl-presale-news.yml` 의 `schedule:` 주석 처리. `workflow_dispatch` 는 남겨 수동 실행 가능.

## 근거 (2026-12-01 실측)

| | 수정(c124a28) 후 10-19~11-30, 7회 | 전체 |
|---|---|---|
| presale_discoveries 신규 적재 | 0건 | 116건 (08-10~10-14) |
| confirmed_at | 0건 | 0건 |
| new_listing_id 연결 | 0건 | 0건 |

- 7회 전부 `event=schedule`, `success`, `[runstat] status=ok` — **고장이 아니다**
- 11-30 run `46360398291`: 기사 16건 → 창원·김해 단지 4곳(센트럴 아이파크·한신더휴 메가센텀·메가시티자이·김해 신문 센트럴 아이파크) **전부 `new_listings`/`presale_discoveries`에 이미 존재해 SKIP**. 나머지는 타 지역·주소 없음
- 즉 판정표의 "a=0 → 창원에 분양 뉴스가 없다"가 아니라 **"뉴스는 있는데 기존 경로가 이미 다 잡는다"** — 중복 수집기

## 건드리지 않은 것
- `crawl-presale.yml` (분양 상세 크롤, 화·목, `data_sources.presale-crawl`) — 별개 작업, 유지
- `presale_discoveries` 기존 116행 — 삭제하지 않음
- 감시견: `schedule:` 이 없으면 수동 전용으로 자동 제외된다(ax-sub `prompts/03-감시견.md` 판정식). 프롬프트 수정 불필요

## 재개 조건
기존 `new_listings` 경로가 못 잡는 창원·김해 분양 단지가 확인되면 `schedule:` 주석을 푼다.
