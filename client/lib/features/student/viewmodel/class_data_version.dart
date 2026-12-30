import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tang len moi khi hoc vien vua doi trang thai mot lop (dang ky xong, bat/tat
/// bao cho trong) de Trang chu, tab Buoi hoc va Lich hoc tai lai, hien cung
/// si so/trang thai voi man Chi tiet lop.
class ClassDataVersionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final classDataVersionProvider =
    NotifierProvider<ClassDataVersionNotifier, int>(
      ClassDataVersionNotifier.new,
    );
