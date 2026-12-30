import 'package:client/core/constants/server_constant.dart';
import 'package:url_launcher/url_launcher.dart';

/// Trang phap ly do server phuc vu (`/legal/*`), dung cho app va Google Play.
class LegalLinks {
  static String get terms => '${ServerConstant.serverURL}/legal/terms';
  static String get privacy => '${ServerConstant.serverURL}/legal/privacy';
  static String get accountDeletion =>
      '${ServerConstant.serverURL}/legal/account-deletion';

  static Future<bool> open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}
