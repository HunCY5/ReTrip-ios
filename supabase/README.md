# Supabase 운영 가이드

## 최소 지원 버전 변경 (강제 업데이트)

`app_version_policy` 테이블의 `minimum_version`보다 낮은 버전의 앱은 업데이트 전까지 사용할 수 없습니다. 앱 실행 시와 백그라운드에서 돌아올 때 확인합니다.

| bundle_id | 대상 |
| --- | --- |
| `com.swyp.VibeTrip` | 배포용 앱 (실제 사용자) |
| `com.swyp.VibeTrip.dev` | 개발용 앱 |

- 1.0.10부터 적용됩니다. 1.0.9 이하 버전은 막을 수 없습니다.
- 확인에 실패하면(네트워크 오류 등) 앱 사용을 막지 않습니다.

### 변경 순서

새 버전이 스토어에 보이기 전에 값을 올리면 사용자가 업데이트할 수 없는 상태로 막힙니다. 아래 순서를 지켜 주세요.

1. 새 버전이 심사를 통과하고 출시될 때까지 기다립니다.
2. 단계적 출시를 사용했다면 모든 사용자에게 출시합니다.
3. 실제 기기의 App Store에서 새 버전과 업데이트 버튼이 보이는지 확인합니다. 지역별 반영에 몇 시간이 걸릴 수 있습니다.
4. Supabase 대시보드의 SQL Editor에서 값을 올립니다.

```sql
update public.app_version_policy
set minimum_version = '1.0.11', updated_at = now()
where bundle_id = 'com.swyp.VibeTrip';
```

`minimum_version`에는 스토어에 출시된 버전 이하의 값만 넣습니다.

### 되돌리기

값을 다시 낮추면, 막혀 있던 사용자가 앱으로 돌아올 때 안내가 사라집니다.

```sql
update public.app_version_policy
set minimum_version = '1.0.0', updated_at = now()
where bundle_id = 'com.swyp.VibeTrip';
```

### 테스트

개발용 앱(`com.swyp.VibeTrip.dev`)의 값만 바꿔 확인하고, 끝나면 `1.0.0`으로 되돌립니다. 배포용 앱의 값은 테스트에 사용하지 않습니다.

## AI 음악 신고 확인

앱에서 "AI 음악 신고하기"를 선택하면 `album_music_report` 테이블에 저장되고, 새 신고는 디스코드로 알립니다. 디스코드에는 신고 번호, 사유, 시각만 보내며 가사는 아래 방법으로 확인합니다.

- 같은 음악은 한 건으로 유지합니다. 다시 신고하면 사유만 바뀌고 디스코드 알림은 가지 않습니다.
- `lyrics`는 신고한 시점의 가사입니다. 연주곡이거나 재생성에 실패한 앨범이면 비어 있습니다.
- 앨범을 삭제해도 신고 내역은 남지만 `album_id`가 비고 음악은 들을 수 없습니다. 회원이 탈퇴하면 신고 내역도 삭제됩니다.

| reason | 신고 사유 |
| --- | --- |
| `INAPPROPRIATE_LYRICS` | 부적절하거나 불쾌한 가사 |
| `COPYRIGHT` | 저작권 침해 의심 |
| `ETC` | 기타 |

### 신고 조회

Supabase 대시보드의 SQL Editor에서 실행합니다.

```sql
select id, reason, album_id, music_path, lyrics, created_at, updated_at
from public.album_music_report
order by updated_at desc;
```

음악은 Storage의 `music` 버킷에서 `music_path` 위치의 파일로 확인합니다. 신고 후 음악을 재생성했다면 이전 파일은 남아 있지 않습니다.

### 디스코드 알림 설정

1. 디스코드 채널 설정 > 연동 > 웹후크에서 새 웹후크를 만들고 URL을 복사합니다.
2. Supabase 대시보드의 Edge Functions > Secrets에 `DISCORD_REPORT_WEBHOOK_URL` 이름으로 등록합니다.

웹후크 URL을 아는 사람은 누구나 채널에 글을 쓸 수 있으므로 저장소나 메신저에 올리지 않습니다. 유출되면 디스코드에서 웹후크를 삭제하고 새로 등록합니다.

등록하지 않았거나 디스코드 전송에 실패해도 신고는 저장됩니다. 실패 기록은 `report-music` 함수의 로그에서 확인합니다.

## 문의 확인과 답장

앱의 "문의하기"로 보낸 내용은 `inquiry` 테이블에 저장되고, 새 문의는 디스코드로 알립니다. 디스코드에는 문의 번호, 유형, 앱 버전, 시각만 보내며 이메일과 내용은 아래 방법으로 확인합니다.

- 회원당 24시간에 10건까지 보낼 수 있습니다.
- 회원이 탈퇴하면 문의 내역도 삭제됩니다.

| category | 문의 유형 |
| --- | --- |
| `BUG` | 오류 신고 |
| `SUGGESTION` | 기능 제안 |
| `ETC` | 기타 |

### 문의 조회

Supabase 대시보드의 SQL Editor에서 실행합니다.

```sql
select id, category, reply_email, content, app_version, os_version, device_model, created_at
from public.inquiry
order by id desc;
```

### 답장

운영 메일(`vibetrip26@gmail.com`)에서 `reply_email` 주소로 답장합니다. 앱에는 답변을 보여 주는 기능이 없습니다.

주소가 `@privaterelay.appleid.com`으로 끝나면 애플의 이메일 가리기 주소라서, Apple Developer에 등록한 메일 주소로 보낸 답장만 전달됩니다.

### 디스코드 알림 설정

[AI 음악 신고의 디스코드 알림 설정](#디스코드-알림-설정)과 같은 방법으로 문의용 채널의 웹후크를 만들고, `DISCORD_INQUIRY_WEBHOOK_URL` 이름으로 등록합니다. 실패 기록은 `send-inquiry` 함수의 로그에서 확인합니다.

## 하루 음악 생성 횟수 제한

회원별로 하루에 만들 수 있는 음악 수를 `music_generation_policy` 테이블의 `daily_limit`으로 관리합니다. 배포용 앱과 개발용 앱의 모든 회원에게 함께 적용되며, 앱을 배포하지 않아도 바로 반영됩니다.

| daily_limit | 동작 |
| --- | --- |
| 비어 있음(`null`) | 무제한. 앱에 남은 횟수를 표시하지 않음 |
| 1 이상 | 하루에 그 횟수까지 생성 가능 |
| 0 | 모든 생성 요청 거절 |

- 한국 시간 자정에 초기화되고, 음악 재생성도 같은 횟수에 포함됩니다.
- 생성에 실패하면 횟수를 돌려줍니다. 앨범을 삭제해도 사용한 횟수는 줄지 않습니다.
- 횟수 안내가 없는 1.0.9 이하 앱에서는 제한에 걸리면 일반 오류로 표시됩니다. 안내가 들어간 앱을 출시한 뒤 제한을 설정합니다.

### 제한 변경

Supabase 대시보드의 SQL Editor에서 실행합니다.

```sql
update public.music_generation_policy set daily_limit = 5;
```

문제가 생기면 무제한으로 되돌립니다.

```sql
update public.music_generation_policy set daily_limit = null;
```

### 오늘 사용 현황 조회

```sql
select member_id, public.count_today_music_generations(member_id) as used_count
from public.music_generation_usage
group by member_id
order by used_count desc;
```
