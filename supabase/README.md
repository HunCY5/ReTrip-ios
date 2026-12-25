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
