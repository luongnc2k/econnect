# Điều Hướng — EConnect Flutter Client

Sử dụng **go_router** (`^15.x`). Toàn bộ cấu hình nằm tại:

```
client/lib/core/router/app_router.dart
```

---

## Bảng route

| Constant (`AppRoutes`) | Path | Màn hình | Xác thực |
|---|---|---|---|
| `login` | `/login` | `LoginScreen` | Public |
| `signup` | `/signup` | `SignupScreen` | Public |
| `paymentReturn` | `/payment-return` | `PaymentReturnScreen` (deep link `econnect://payment-return`) | Public |
| `notifications` | `/notifications` | `NotificationsScreen` | ✓ |
| `userProfile` | `/user/:userId` | `UserProfileScreen` | ✓ |
| `studentHome` | `/student` | `StudentNavShell` (Trang chủ, Lịch học, Buổi học, Hồ sơ) | ✓ học viên |
| `studentSearch` | `/student/search` | `UserSearchScreen` | ✓ học viên |
| `classDetail` | `/student/class` | `ClassDetailScreen` (`extra: ClassSession`) | ✓ học viên |
| `studentMyProfile` / `studentEditMyProfile` | `/student/profile`, `/student/profile/edit` | `MyProfileScreen`, `EditMyProfileScreen` | ✓ học viên |
| `studentBankSetup` | `/student/bank-setup` | `EditMyProfileScreen(requireBankSetup: true)` | ✓ |
| `teacherHome` | `/teacher` | `TutorNavShell` (Trang chủ, Lịch dạy, Thanh toán, Hồ sơ) | ✓ gia sư |
| `teacherCreateClass` | `/teacher/create-class` | `TeacherBankAccountGate` → `CreateClassScreen` | ✓ gia sư |
| `teacherClassDetail` | `/teacher/class` | `TutorClassDetailScreen` (`extra: ClassSession`) | ✓ gia sư |
| `teacherClassSummary` | `/teacher/class-summary/:classCode` | `TutorClassSummaryScreen` | ✓ gia sư |
| `teacherMyProfile` / `teacherEditMyProfile` | `/teacher/profile`, `/teacher/profile/edit` | `MyProfileScreen`, `EditMyProfileScreen` | ✓ gia sư |
| `teacherBankSetup` | `/teacher/bank-setup` | `EditMyProfileScreen(requireBankSetup: true)` | ✓ |

## Chặn truy cập theo xác thực

Router tự động redirect dựa trên trạng thái `currentUserProvider`:

```
Chưa login  →  bất kỳ route nào  →  /login
Đã login    →  /login hoặc /signup  →  /student (student) hoặc /teacher (teacher)
```

Không cần xử lý auth thủ công trong từng màn hình.

Ngoài ra:

```
Gia sư vào /student/*  →  /teacher        Học viên vào /teacher/*  →  /student
Gia sư đã có tài khoản ngân hàng vào /teacher/bank-setup  →  /teacher
```

**Tài khoản ngân hàng không chặn ở router.** Thiếu tài khoản chỉ chặn hai hành động: tạo lớp (route bọc `TeacherBankAccountGate`, hiện màn giải thích + nút mở `/teacher/bank-setup`) và đăng ký lớp (chi tiết lớp hiện thẻ yêu cầu, `push` tới `/student/bank-setup`). Màn thiết lập ngân hàng luôn thoát được: quay lại, hoặc nút đóng về trang chủ khi không có trang trước.

---

## Cách điều hướng

### Không truyền data

```dart
context.go(AppRoutes.login);
context.go(AppRoutes.studentHome);
```

### Truyền data qua `extra`

Dùng khi cần truyền object phức tạp, không serialize được trên URL:

```dart
context.go(AppRoutes.classDetail, extra: session);
```

Nhận ở màn hình đích (`app_router.dart` xử lý):

```dart
// Đã có sẵn trong router, không cần làm thêm
builder: (context, state) {
  final session = state.extra as ClassSession;
  return ClassDetailScreen(session: session);
}
```

### `push` giữ back stack, `go` thay toàn bộ stack

```dart
context.go('/student');
context.push('/student/class', extra: session);
```

> Dùng `go` khi chuyển tab hoặc sau login/logout.
> Dùng `push` khi mở màn hình chi tiết từ danh sách.

### Quay lại

```dart
context.pop();
context.canPop();
```

---

## Thêm màn hình mới

### 1. Khai báo constant

```dart
// app_router.dart
abstract class AppRoutes {
  // ... existing routes
  static const studentProfile = '/student/profile';
}
```

### 2. Đăng ký route

**Route độc lập (top-level):**

```dart
GoRoute(
  path: AppRoutes.studentProfile,
  builder: (context, _) => const StudentProfileScreen(),
),
```

**Route con (sub-route, có back stack từ parent):**

```dart
GoRoute(
  path: AppRoutes.studentHome,
  builder: (context, _) => const StudentNavShell(),
  routes: [
    GoRoute(
      path: 'profile',
      builder: (context, _) => const StudentProfileScreen(),
    ),
  ],
),
```

**Route cần truyền data:**

```dart
GoRoute(
  path: 'profile',
  builder: (context, state) {
    final userId = state.extra as String;
    return StudentProfileScreen(userId: userId);
  },
),
```

### 3. Điều hướng đến route mới

```dart
context.push(AppRoutes.studentProfile);
context.push(AppRoutes.studentProfile, extra: userId);
```

---

## Lưu ý

- Không dùng `Navigator.push` hoặc `MaterialPageRoute`; hãy dùng `context.go` hoặc `context.push` để auth guard và deep link hoạt động đúng.
- Khi logout, gọi `context.go(AppRoutes.login)` để xóa toàn bộ stack.
- `extra` không tồn tại sau hot restart; nếu màn hình cần restore từ deep link, hãy dùng `pathParameters` hoặc `queryParameters` thay thế.
