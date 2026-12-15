# 단계 5 제안: 서버 운영 방식과 Firebase 판단

작성 2026-12-14. 작업 브랜치 `feature/stage-5-ops`. **아직 결정 전**이며, 계정 생성·유료 리소스·배포는 하지 않았다.

## 결론

1. **지금(친구 몇 명 시험):** 내 PC + Cloudflare Tunnel. 비용 0원(고정 주소를 쓰려면 도메인 값만).
2. **상시 운영:** AWS Lightsail 2GB(월 $12, 서울 리전 가격은 가입 때 확인)를 추천한다. 1GB(월 $7)도 들어가지만 여유가 작다.
3. **무료로 상시 운영해 보고 싶다면:** Oracle Always Free. 다만 한도 변경과 회수 정책이 있어 믿고 맡기기는 어렵다.
4. **Firebase로 옮기기는 권하지 않는다.** 서버를 다시 짜야 하고 얻는 것이 적다.

## 지금 서버가 필요로 하는 것

- **항상 켜진 서버 1대.** 진행 중인 경기·대기열·친구 방이 메모리에 있어, 잠들거나 재시작하면 사라지고 2대 이상으로 늘릴 수 없다.
- Java 25(Spring Boot)와 PostgreSQL.
- 웹소켓과 HTTPS.

"안 쓰면 잠드는" 방식의 서비스는 이 구조와 맞지 않는다.

## 실측 (2026-12-14, 내 PC, 힙 256MB, 로컬 접속)

| 항목 | 20명 동시 대결 | 100명 동시 대결 |
| --- | --- | --- |
| 초당 요청 | 45 | 225 |
| 응답 시간 중앙값 / 95% | 2ms / 12ms | 1ms / 6ms |
| 서버 메모리 | 약 234MB | 약 238MB |
| CPU(PC 코어 1개 기준) | 16% | 22% |
| 5xx 오류 | 0 | 0 |

- 요청 1건: 보냄 약 360B, 받음 약 990B (TLS 제외).
- 테스트 DB 크기 8.6MB. PostgreSQL 메모리는 프로세스 합계 약 270MB였으나 공유 메모리가 중복 계산된 값이다.
- 한계: 60초 측정, 네트워크 지연 없음, 클라우드의 작은 CPU는 이 PC보다 느리다. 100명이 한계라는 뜻이 아니라, 100명까지는 문제가 없었다는 뜻이다.

## 트래픽 추정

실제 사용자가 아직 없어 가정이다. 앱은 대결 중 1초 폴링에 웹소켓 sync가 더해져 1명당 초당 약 2번 요청한다. 1명이 1시간 대결하면 약 7,200건, 내려받기 약 7MB.

| 규모 | 월 대결 시간 합계 | 요청 | 내려받기 |
| --- | --- | --- | --- |
| 친구끼리 (10명 × 10시간) | 100시간 | 72만 | 약 0.7GB |
| 작게 공개 | 1,000시간 | 720만 | 약 7GB |
| 잘 됐을 때 | 10,000시간 | 7,200만 | 약 71GB |

후속 개선: 서버가 바뀐 것이 없어도 매초 모든 접속에 sync를 보낸다. 바뀔 때만 보내면 요청을 절반 가까이 줄일 수 있다.

## 후보 비교

"확인"은 공식 페이지를 직접 읽은 것, "2차"는 검색에 나온 블로그·비교 글이다. 2차 수치는 가입 전에 다시 확인해야 한다. 가격은 부가세·환율에 따라 달라진다.

### 무료로 시작

| 후보 | 비용 | 맞는가 | 주의 | 근거 |
| --- | --- | --- | --- | --- |
| 내 PC + Cloudflare 임시 터널 | 0원 | 시험용 | 계정·도메인 불필요. 켤 때마다 주소가 바뀌어 **APK를 다시 빌드**해야 한다. 동시 요청 200개 제한(초과 시 429), 가동 보장 없음, 공식적으로 시험용 | 확인 |
| 내 PC + Cloudflare 고정 터널 | 도메인 값 | 친구 시험 | 터널은 무료 플랜 가능, Cloudflare에 연결한 도메인 필요. PC가 켜져 있어야 함 | 2차 |
| Oracle Always Free | 0원 | 상시 가능 | ARM 2 OCPU·12GB, 디스크 200GB, 월 10TB. 7일간 CPU·네트워크·메모리가 모두 20% 미만이면 회수될 수 있음(우리 서비스는 해당 가능성이 있음). 2026년에 무료 한도가 절반으로 줄었다 | 확인(한도·회수), 2차(축소 경위) |
| Google Cloud e2-micro | 디스크·IP 조건에 따라 0원~월 몇 달러 | 낮음 | 미국 리전만 가능해 한국에서 느림. 1GB 메모리. 공인 IPv4 약 $3.65/월, 무료 전송 월 1GB | 2차 |
| AWS 신규 크레딧 | 최대 $200 | 체험용 | 신규 계정만, 최대 6개월. Lightsail 적용 여부는 확인 필요 | 2차 |
| Azure 무료 계정 | 0원(12개월) | 체험용 | B1s 등 소형 VM 월 750시간. 12개월 뒤 유료. 가입한 계정·리전에 따라 만들 수 없는 경우가 있음. 한국 리전 유료 가격 미확인 | 2차 |

### 저렴한 상시 서버 (서버 1대에 앱과 DB)

| 후보 | 월 비용 | 사양 | 주의 | 근거 |
| --- | --- | --- | --- | --- |
| AWS Lightsail 1GB | $7 | 2 vCPU, 40GB, 2TB 전송 | 메모리가 빠듯해 스왑 설정 필요 | 확인(가격·사양), 서울 가격은 미확인 |
| **AWS Lightsail 2GB** | **$12** | 2 vCPU, 60GB, 3TB | 추천 | 위와 같음 |
| 카페24 가상서버 1GB | 9,000원 + 설치비 22,000원 | 30GB, 300GB 전송 | 국내. 설치비 있음 | 2차 |
| iwinv 1GB | 6,160원 | 공유형 | 국내 최저가 수준 | 2차 |
| 네이버 클라우드 Micro 1GB | 약 11,935원 | 디스크 10GB, 전송 20GB | 디스크·전송이 작고 공인 IP 별도 | 2차 |
| Hetzner | €5.49부터(독일) | 소형 | 2026년 두 차례 인상. 싱가포르 가격 미확인 | 2차 |
| Vultr 서울 1GB | 약 $5 | 1 vCPU, 25GB, 1TB 전송 | 서울 리전. 2GB는 자료마다 $10~12. 공식 페이지는 조회를 거부함 | 2차 |
| DigitalOcean 1GB / 2GB | $6 / $12 | 소형 | 서울 리전 정보 없음(싱가포르가 후보) | 2차 |

### 관리형·서버리스

| 후보 | 맞는가 | 이유 | 근거 |
| --- | --- | --- | --- |
| Cloudflare Containers | 낮음 | 월 $5 플랜 필수 + 사용량. basic(1GiB)을 계속 켜면 대략 월 $12 이상(추산). 디스크가 유지되지 않아 DB를 따로 둬야 하고, 잠들면 경기가 사라진다. 한국 전송 $0.05/GB(월 500GB 포함) | 확인(단가), 추산 |
| Cloudflare Workers만 | 불가 | Java 서버를 그대로 돌릴 수 없어 다시 짜야 한다 | 일반 지식 |
| Render | 낮음 | 무료는 15분 유휴 시 잠듦. 유료 약 $7(512MB) + DB 별도 | 2차 |
| Railway / Fly.io / Koyeb | 보류 | 무료 조건이 자주 바뀌고 자료가 서로 다르다. 사용량 과금 | 2차 |
| Google Cloud Run | 보류 | 상태가 메모리에 있어 항상 1개를 켜 둬야 한다. 요금 페이지를 읽지 못함 | 확인 못 함 |
| Neon(DB만) | 보조 | 무료 1GB·월 100 CU시간. 서버가 연결을 계속 잡고 있으면 시간이 모자랄 수 있다(추정) | 2차 |

## Firebase 판단

| 항목 | 내용 |
| --- | --- |
| 서버 전체 이전 | 서버 판정 코드를 Cloud Functions로, DB를 Firestore로 다시 짜야 한다. Cloud Functions는 종량제(Blaze)에서만 쓸 수 있다(확인) |
| 무료 한도 | Firestore 하루 읽기 5만·쓰기 2만(확인) |
| 장점 | 서버 관리가 없고, 실시간 구독으로 폴링이 사라진다 |
| 단점 | 30초 제한·매칭·서든데스를 다시 만들고 다시 검증해야 한다. 지금까지의 서버 테스트 43건을 다시 써야 한다 |

판단: **데이터와 판정은 옮기지 않는다.** 알림(FCM), 오류 수집(Crashlytics), 테스트 배포(App Distribution)는 필요해질 때 하나씩 따로 붙인다(요금 조건은 그때 확인).

## 외부에 열기 전에 할 일

- ~~로그인·가입 시도 제한~~ 2026-12-14 추가(`AuthLimits`, 규칙은 `docs/DECISIONS.md`). **터널을 열 때 `CLIENT_IP_HEADER=CF-Connecting-IP`를 설정해야 한다.** 설정하지 않으면 모든 접속이 같은 IP로 보여 제한을 함께 쓴다. 남은 점: 여러 IP에서 한 계정을 나눠 대입하는 공격은 막지 못한다.
- 리액션 제한은 계정 단위뿐이다. IP 단위 제한을 함께 둔다.
- HTTPS만 허용하고, 서버는 지금처럼 `127.0.0.1`에 두고 터널이나 프록시를 앞에 둔다.
- 앱이 `https`·`wss` 주소로 접속하는지 확인한다(외부 주소로는 아직 시험하지 않았다).
- 운영용 `JWT_SECRET`·DB 비밀번호를 새로 만든다. 개발용 값을 옮기지 않는다.
- DB 백업과 복구 확인.
- Play 스토어 출시 전: refresh token(`docs/DECISIONS.md`), 개인정보 처리방침, 계정 삭제 기능.

## 제안하는 순서

| 순서 | 할 일 | 비용 | 승인 |
| --- | --- | --- | --- |
| 1 | 로그인·가입 시도 제한 추가 | 0원 | 작업 승인 |
| 2 | 임시 터널로 친구 1~2명 시험 | 0원 | 외부 공개 승인 |
| 3 | 도메인 구입 + 고정 터널 | 연간 도메인 값 | 구입 승인 |
| 4 | 사용자가 늘면 Lightsail 2GB로 이전 | 월 $12 | 유료 리소스 승인 |

도메인은 Cloudflare가 원가로 판매한다고 안내한다(확인). `.com` 가격 자체는 그 페이지에 없었다.

## 출처

- AWS Lightsail 요금: https://aws.amazon.com/lightsail/pricing/
- Oracle Always Free: https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm
- Cloudflare Containers 요금: https://developers.cloudflare.com/containers/pricing/
- Cloudflare 임시 터널: https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/trycloudflare/
- Cloudflare Registrar: https://www.cloudflare.com/products/registrar/
- Firebase 요금: https://firebase.google.com/pricing
- 2차 자료: [고정 터널 조건](https://flaviocopes.com/cloudflare-tunnel/), [Oracle 한도 축소](https://www.infoq.com/news/2026/07/oracle-cloud-free-tier-limits/), [Google e2-micro](https://yangworks.dev/guides/google-cloud-free-tier-e2-micro), [AWS 크레딧](https://aws.amazon.com/about-aws/whats-new/2025/07/aws-free-tier-credits-month-free-plan/), [Hetzner 인상](https://northflank.com/blog/hetzner-cloud-server-price-increases), [PaaS 비교](https://techsy.io/en/blog/railway-vs-render-vs-fly-io), [Neon](https://neon.com/blog/how-to-make-the-most-of-neons-free-plan), [국내 서버 비교](https://futureinfra.ai/blog/cloud-compare), [Azure 무료 VM](https://yangworks.dev/guides/azure-free-account-vm), [Vultr 서울](https://github.com/jgbdet/vultr-seoul-vps), [DigitalOcean](https://vpsproof.com/blog/digitalocean-pricing)
