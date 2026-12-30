# Deploy EConnect Server lên Google Cloud

Tài liệu này mô tả hạ tầng production hiện tại và cách dựng lại từ đầu khi cần.

> **Lịch sử:** đến tháng 5/2026 server chạy trên project `econnect-prod`. Đến tháng 12/2026 không còn tài khoản nào truy cập được project đó (nhiều khả năng đã bị xóa), dữ liệu cũ mất. Ngày 28/12/2026 toàn bộ hạ tầng được dựng lại trên project **`econnect-vht`**.

## Kiến trúc

```
Flutter app ──HTTPS──> Cloud Run "econnect-server" (FastAPI) <── GitHub Actions (WIF)
                         │   │   │
        Cloud SQL socket │   │   │ VPC connector ──> Cloud NAT ──> payOS
                         v   │   │                   (IP tĩnh 35.240.175.206)
              Cloud SQL "econnect-db"
                             │
                             v
              Cloud Storage: 4 bucket econnect-*

Cloud Scheduler ──(x-job-secret)──> /payments/jobs/*
Secret Manager ──> biến môi trường của Cloud Run
```

## Hạ tầng hiện tại

| Thành phần | Giá trị |
|---|---|
| Project | `econnect-vht` (project number `327836936974`), region `asia-southeast1` |
| Billing | `01C843-A0C573-849D3B` (free trial của `danglvh.work@gmail.com`) |
| Owner | `danglvh.work@gmail.com`, `kysuchoirap@gmail.com` |
| Cloud Run | service `econnect-server`, URL `https://econnect-server-327836936974.asia-southeast1.run.app` |
| Service account của server | `econnect-server@econnect-vht.iam.gserviceaccount.com`: `cloudsql.client`, `secretmanager.secretAccessor`, `storage.objectAdmin`, `firebasecloudmessaging.admin` |
| Cloud SQL | `econnect-db`, PostgreSQL 15, `db-f1-micro`, HDD 10 GB, backup tự động hằng ngày 19:00 UTC (02:00 giờ VN) giữ 7 bản, bật chống xóa instance (từ 30/12/2026), `sslMode=ENCRYPTED_ONLY`, không có authorized network. Database `econnectdb`, user `econnect` |
| Bucket | `econnect-class-thumbnails`, `econnect-user-avatars`, `econnect-teacher-docs`, `econnect-class-materials`, tất cả đều public read (`allUsers` → `Storage Object Viewer`) |
| Artifact Registry | `asia-southeast1-docker.pkg.dev/econnect-vht/econnect/server` |
| Mạng ra ngoài | VPC connector `econnect-connector` (`10.8.0.0/28`) → router `econnect-router` → NAT `econnect-nat` với IP tĩnh `econnect-egress-ip` = **`35.240.175.206`** (đăng ký whitelist payout trên payOS) |
| GitHub deploy | WIF pool `github`, provider `github-provider`, chỉ cho repo `luongnc2k/econnect`, deploy bằng `github-deployer@econnect-vht.iam.gserviceaccount.com` (`run.admin`, `artifactregistry.writer`, `actAs` lên `econnect-server`) |
| Cloud Scheduler | 4 job `econnect-*` (xem [bên dưới](#cloud-scheduler)) |

Lý do chọn cấu hình tiết kiệm và cách nâng lên khi tải tăng: xem [`scaling-roadmap.md`](scaling-roadmap.md).

### Secret Manager

| Secret | Nguồn |
|---|---|
| `JWT_SECRET`, `ADMIN_CREATE_SECRET`, `JOB_SECRET` | Sinh ngẫu nhiên lúc dựng |
| `DATABASE_URL` | `postgresql+psycopg2://econnect:<PASS>@/econnectdb?host=/cloudsql/econnect-vht:asia-southeast1:econnect-db` |
| `PAYOS_CLIENT_ID`, `PAYOS_API_KEY`, `PAYOS_CHECKSUM_KEY` | Kênh thanh toán trên payOS |
| `PAYOS_PAYOUT_CLIENT_ID`, `PAYOS_PAYOUT_API_KEY`, `PAYOS_PAYOUT_CHECKSUM_KEY` | Kênh chi (payout) trên payOS |

| `SMTP_USERNAME`, `SMTP_PASSWORD` | Gmail `econnectedu2k@gmail.com` + App Password (tạo 30/12/2026), cho mã xác minh email và quên mật khẩu |

Chỉ hai Owner và `econnect-server` đọc được giá trị secret. `PAYOS_PAYOUT_PARTNER_CODE` không dùng: đây là mã đối tác tích hợp của payOS, chỉ cần khi EConnect là đối tác phần mềm của payOS.

**Đổi giá trị một secret:** thêm version mới, rồi deploy lại (workflow luôn lấy `:latest`):

```bash
printf %s "GIA_TRI_MOI" | gcloud secrets versions add TEN_SECRET --data-file=- --project econnect-vht
```

Nếu đổi `JOB_SECRET`, cập nhật luôn header của 4 job Scheduler (`gcloud scheduler jobs update http ... --update-headers=x-job-secret=...`).

### Bật gửi email (Gmail SMTP)

Chưa có `SMTP_*` thì server không bắt xác minh email và "Quên mật khẩu" báo gọi hotline. Để bật:

1. Tạo một Gmail riêng cho EConnect, bật Xác minh 2 bước, vào <https://myaccount.google.com/apppasswords> tạo App Password (16 ký tự).
2. Tạo secret và cho service account của Cloud Run đọc (`gcloud run services describe econnect-server --region asia-southeast1 --format="value(spec.template.spec.serviceAccountName)"` để lấy tên):
   ```bash
   printf %s "ten.gmail@gmail.com" | gcloud secrets create SMTP_USERNAME --data-file=- --project econnect-vht
   printf %s "APP_PASSWORD_16_KY_TU" | gcloud secrets create SMTP_PASSWORD --data-file=- --project econnect-vht
   gcloud secrets add-iam-policy-binding SMTP_USERNAME --member=serviceAccount:<SA> --role=roles/secretmanager.secretAccessor --project econnect-vht
   gcloud secrets add-iam-policy-binding SMTP_PASSWORD --member=serviceAccount:<SA> --role=roles/secretmanager.secretAccessor --project econnect-vht
   ```
3. Thêm `SMTP_USERNAME=SMTP_USERNAME:latest,SMTP_PASSWORD=SMTP_PASSWORD:latest` vào `--update-secrets` trong `deploy-server.yml` rồi deploy. Không thêm trước khi secret tồn tại, nếu không deploy lỗi.

Biến tùy chọn: `SMTP_HOST` (mặc định `smtp.gmail.com`), `SMTP_PORT` (587), `SMTP_FROM` (mặc định `EConnect <SMTP_USERNAME>`). Gmail cá nhân gửi được khoảng 500 email/ngày.

## Deploy

Workflow `.github/workflows/deploy-server.yml` build image, đẩy lên Artifact Registry và deploy Cloud Run.

- Tự chạy khi push lên `main` có thay đổi trong `server/**` hoặc chính file workflow. Push lên branch khác hoặc mở PR thì không deploy.
- Chạy tay: GitHub, tab **Actions**, chọn **Deploy Server**, bấm **Run workflow**.
- Cần 2 GitHub secret: `WIF_PROVIDER` = `projects/327836936974/locations/global/workloadIdentityPools/github/providers/github-provider` và `WIF_SERVICE_ACCOUNT` = `github-deployer@econnect-vht.iam.gserviceaccount.com`.
- Biến môi trường dùng `--update-env-vars`, secret dùng `--update-secrets`, nên những gì cấu hình ngoài workflow không bị xóa.
- Trước khi build, workflow chạy `compileall` và `scripts/check_backend_imports.py` để bắt lỗi import sớm.

Kiểm tra sau deploy:

```bash
URL=https://econnect-server-327836936974.asia-southeast1.run.app
curl $URL/health/live
curl $URL/health/ready        # phải có "database":"ok"
```

Bảng được tạo tự động khi server khởi động (`AUTO_INIT_SCHEMA` mặc định bật). Database mới thì tạo admin bằng `POST /auth/create-admin` với header `x-admin-secret` (giá trị trong secret `ADMIN_CREATE_SECRET`).

## Cloud Scheduler

Múi giờ `Asia/Ho_Chi_Minh`, phương thức `POST`, header `x-job-secret`. `INTERNAL_JOB_RUNNER_ENABLED` để `false` trên production để job không chạy hai lần.

| Job | Lịch | Endpoint |
|---|---|---|
| `econnect-notify-classes-starting-soon` | `*/5 * * * *` | `/payments/jobs/notify-classes-starting-soon` |
| `econnect-cancel-underfilled-classes` | `*/5 * * * *` | `/payments/jobs/cancel-underfilled-classes` |
| `econnect-release-eligible-payouts` | `*/15 * * * *` | `/payments/jobs/release-eligible-payouts` |
| `econnect-sync-payout-statuses` | `*/10 * * * *` | `/payments/jobs/sync-payout-statuses` |

Chạy thử một job: `gcloud scheduler jobs run econnect-sync-payout-statuses --location asia-southeast1 --project econnect-vht`.

## Dựng lại từ đầu

Các lệnh đã dùng ngày 28/12/2026. Thay `P` nếu dựng sang project khác, rồi sửa `PROJECT_ID`, `IMAGE` và URL trong `deploy-server.yml`.

```bash
P=econnect-vht; R=asia-southeast1; PN=$(gcloud projects describe $P --format="value(projectNumber)")

# 1. Billing + API
gcloud billing projects link $P --billing-account=<BILLING_ACCOUNT_ID>
gcloud services enable run.googleapis.com sqladmin.googleapis.com secretmanager.googleapis.com \
  artifactregistry.googleapis.com vpcaccess.googleapis.com compute.googleapis.com \
  cloudscheduler.googleapis.com iamcredentials.googleapis.com iam.googleapis.com sts.googleapis.com --project $P

# 2. Artifact Registry, bucket
gcloud artifacts repositories create econnect --repository-format=docker --location=$R --project $P
for b in class-thumbnails user-avatars teacher-docs class-materials; do
  gcloud storage buckets create gs://econnect-$b --project $P --location=$R --uniform-bucket-level-access
  gcloud storage buckets add-iam-policy-binding gs://econnect-$b --member=allUsers --role=roles/storage.objectViewer
done

# 3. Cloud SQL
gcloud sql instances create econnect-db --project $P --database-version=POSTGRES_15 --edition=ENTERPRISE \
  --tier=db-f1-micro --region=$R --storage-size=10 --storage-type=HDD --no-backup
gcloud sql instances patch econnect-db --ssl-mode=ENCRYPTED_ONLY --project $P
gcloud sql databases create econnectdb --instance=econnect-db --project $P
gcloud sql users create econnect --instance=econnect-db --password=<PASS> --project $P

# 4. Service account cho server
gcloud iam service-accounts create econnect-server --project $P
for r in roles/cloudsql.client roles/secretmanager.secretAccessor roles/storage.objectAdmin roles/firebasecloudmessaging.admin; do
  gcloud projects add-iam-policy-binding $P --member=serviceAccount:econnect-server@$P.iam.gserviceaccount.com --role=$r --condition=None
done

# 5. IP tĩnh cho payOS
gcloud compute addresses create econnect-egress-ip --region=$R --project $P
gcloud compute routers create econnect-router --network=default --region=$R --project $P
gcloud compute routers nats create econnect-nat --router=econnect-router --region=$R \
  --nat-all-subnet-ip-ranges --nat-external-ip-pool=econnect-egress-ip --project $P
gcloud compute networks vpc-access connectors create econnect-connector --network=default --region=$R \
  --range=10.8.0.0/28 --min-instances=2 --max-instances=3 --machine-type=e2-micro --project $P

# 6. Secret (lặp lại cho từng tên trong bảng Secret Manager)
printf %s "<GIA_TRI>" | gcloud secrets create JWT_SECRET --replication-policy=automatic --data-file=- --project $P

# 7. Workload Identity Federation cho GitHub
gcloud iam service-accounts create github-deployer --project $P
D=github-deployer@$P.iam.gserviceaccount.com
gcloud projects add-iam-policy-binding $P --member=serviceAccount:$D --role=roles/run.admin --condition=None
gcloud projects add-iam-policy-binding $P --member=serviceAccount:$D --role=roles/artifactregistry.writer --condition=None
gcloud iam service-accounts add-iam-policy-binding econnect-server@$P.iam.gserviceaccount.com \
  --member=serviceAccount:$D --role=roles/iam.serviceAccountUser --project $P
gcloud iam workload-identity-pools create github --location=global --project $P
gcloud iam workload-identity-pools providers create-oidc github-provider --location=global \
  --workload-identity-pool=github --issuer-uri=https://token.actions.githubusercontent.com \
  --attribute-mapping=google.subject=assertion.sub,attribute.repository=assertion.repository \
  --attribute-condition="assertion.repository=='luongnc2k/econnect'" --project $P
gcloud iam service-accounts add-iam-policy-binding $D --role=roles/iam.workloadIdentityUser --project $P \
  --member=principalSet://iam.googleapis.com/projects/$PN/locations/global/workloadIdentityPools/github/attribute.repository/luongnc2k/econnect

# 8. Đặt GitHub secret WIF_PROVIDER, WIF_SERVICE_ACCOUNT, rồi chạy workflow Deploy Server

# 9. Cloud Scheduler (lặp lại cho 4 job trong bảng)
gcloud scheduler jobs create http econnect-sync-payout-statuses --project $P --location=$R \
  --schedule="*/10 * * * *" --time-zone=Asia/Ho_Chi_Minh --http-method=POST --attempt-deadline=300s \
  --uri=https://econnect-server-$PN.$R.run.app/payments/jobs/sync-payout-statuses \
  --headers=x-job-secret=<JOB_SECRET>
```

Trên Windows, nếu `gcloud.cmd` báo `'C:\Users\...\Google\Cloud' is not recognized`, nghĩa là đường dẫn cài đặt có khoảng trắng làm hỏng tham số có dấu cách. Gọi gcloud bằng đường dẫn ngắn (`cygpath -d` trong Git Bash), hoặc chạy lệnh trong Google Cloud SDK Shell.

## Việc còn lại

- [x] **Google Sign-In:** OAuth client do Firebase Auth tạo (provider Google). Web `327836936974-ta2kgg...` là `serverClientId` của app (repo variable `GOOGLE_SERVER_CLIENT_ID`); server chấp nhận Web, iOS, Android trong `GOOGLE_OAUTH_CLIENT_IDS`. Android client gắn SHA-1 của upload key; khi bật Play App Signing phải thêm SHA-1 của app signing key vào app Android trong Firebase.
- [x] **Webhook payOS:** đã confirm `https://econnect-server-327836936974.asia-southeast1.run.app/payments/providers/payos/webhook` (gọi lại `POST /payments/providers/payos/confirm-webhook` bằng token admin nếu đổi URL). Còn phải whitelist IP `35.240.175.206` cho kênh payout trên trang payOS.
- [x] **Client:** workflow **Build App** build với URL production; Android ký bằng upload key (`ANDROID_KEYSTORE_*` secrets), package `vn.econnect.app`.
- [x] **Backup Cloud SQL:** đã bật 30/12/2026: `gcloud sql instances patch econnect-db --backup-start-time=19:00 --retained-backups-count=7 --deletion-protection --project econnect-vht`. Xem bản sao lưu: `gcloud sql backups list --instance econnect-db --project econnect-vht`. Muốn xóa instance phải tắt chống xóa trước (`--no-deletion-protection`).
- [ ] **Domain `api.econnect.vn`** (tùy chọn): hiện trỏ tới `103.75.187.242`, không còn dùng. Chạy workflow **Configure Cloud Run Domain**, hoặc `gcloud beta run domain-mappings create --service econnect-server --domain api.econnect.vn --region asia-southeast1 --project econnect-vht`, rồi thêm đúng DNS record Google trả về. Sau đó đổi `SERVER_PUBLIC_URL` và `PAYMENT_PUBLIC_BASE_URL` trong workflow về domain. Domain phải được xác minh (`gcloud domains verify econnect.vn`) bằng tài khoản tạo mapping.
- [ ] **Monitoring:** uptime check cho `/health/ready`, cảnh báo khi tỉ lệ lỗi trên 5% trong 5 phút, và khi disk Cloud SQL trên 80%.
- [ ] **Bảo mật:** `econnect-teacher-docs` đang public read, ai có link đều xem được hồ sơ gia sư. Muốn kín hơn thì chuyển sang private và dùng Signed URL (phải sửa `server/gcs_client.py` và client). Xem xét gỡ `LEGACY_JWT_SECRET` trong `middleware/auth_middleware.py`. Thu hẹp CORS khi có bản web.
- [ ] **Billing:** free trial kéo dài 90 ngày hoặc đến khi hết 300 USD. Hết hạn thì phải Upgrade tài khoản, nếu không dịch vụ sẽ bị dừng.

## Chi phí ước tính (cấu hình tiết kiệm)

| Dịch vụ | Cấu hình | USD/tháng |
|---|---|---|
| Cloud SQL | `db-f1-micro`, HDD 10 GB | ~9 |
| VPC connector | 2 máy `e2-micro` | ~7–10 |
| Cloud NAT + IP tĩnh | 1 IP | ~4–5 |
| Cloud Run | min 0 máy | ~0–3 |
| Storage, Secret Manager, Scheduler, Artifact Registry | | ~1–2 |
| **Tổng** | | **~20–25** |

## Tham khảo

- [Cloud Run](https://cloud.google.com/run/docs)
- [Cloud Run với IP ra ngoài cố định](https://cloud.google.com/run/docs/configuring/static-outbound-ip)
- [Cloud SQL Auth Proxy](https://cloud.google.com/sql/docs/postgres/sql-proxy)
- [Workload Identity Federation cho GitHub](https://cloud.google.com/blog/products/identity-security/enabling-keyless-authentication-from-github-actions)
