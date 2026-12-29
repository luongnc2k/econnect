import 'package:flutter/material.dart';

/// Bang mau EConnect (thiet ke 12/2026): navy lay tu nen logo, xanh duong cho
/// hanh dong chinh, xanh la cua logo cho trang thai tot.
/// Ten mau cu (gradient1/2/3, cardColor, ...) duoc giu de khong vo code cu,
/// nhung da tro sang mau moi.
///
/// Moi cap chu/nen phai dat WCAG 2.2 AA: chu >= 4.5:1, icon va vien o nhap
/// >= 3:1. Kiem tra bang `python scripts/check_contrast.py` sau khi doi mau.
class Pallete {
  // Brand
  static const Color navy = Color(0xFF13233A);
  static const Color navySoft = Color(0xFF22344F);
  static const Color primary = Color(0xFF1E5EDB);
  static const Color primarySoft = Color(0xFFEEF3FD);
  static const Color brandGreen = Color(0xFF6CC04A);
  static const Color success = Color(0xFF2F7D3E);
  static const Color successSoft = Color(0xFFEAF6E7);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSoft = Color(0xFFFEF3E2);
  static const Color danger = Color(0xFFC2353B);
  static const Color star = Color(0xFFF5A524);

  // Light surfaces
  static const Color lightBackground = Color(0xFFF5F7FB);
  // Vien o nhap/nut vien: >= 3:1 voi nen (WCAG 1.4.11)
  static const Color inputBorder = Color(0xFF848FA0);

  static const cardColor = Color(0xFF18273D);
  static const greenColor = brandGreen;
  static const subtitleText = Color(0xffa7b3c4);
  static const inactiveBottomBarItemColor = Color(0xff8a97a8);

  // Dark mode surfaces (navy)
  static const Color backgroundColor = Color(0xFF0F1B2D);
  // Che do toi: nut chinh xanh sang voi chu navy (tranh chu trang tren xanh nhat)
  static const Color darkPrimary = Color(0xFF8AB0F7);
  static const Color darkOnPrimaryContainer = Color(0xFF9CC0FF);
  static const Color darkInputBorder = Color(0xFF62738C);
  static const Color gradient1 = primary;
  static const Color gradient2 = primary;
  static const Color gradient3 = Color(0xFF3B7BEA);
  static const Color borderColor = Color(0xFF2A3B55);
  static const Color whiteColor = Colors.white;
  static const Color greyColor = Colors.grey;
  static const Color errorColor = danger;
  static const Color transparentColor = Colors.transparent;

  static const Color inactiveSeekColor = Colors.white38;

  // Surface colors (light cards)
  static const Color cardSurface = Colors.white;
  static const Color surfaceMuted = Color(0xFFF1F4F9);

  // Border colors
  static const Color borderLight = Color(0xFFE4E9F0);
  static const Color borderStrong = Color(0xFF2F2F2F);
  static const Color borderFilter = inputBorder;

  // Text on light surfaces
  static const Color textPrimary = Color(0xFF0F1B2D);
  static const Color textSecondary = Color(0xFF5F6B7C);
  static const Color textMuted = Color(0xFF667181);
  static const Color textEmphasis = Color(0xFF3D4858);
  static const Color iconMedium = Color(0xFF4B5563);

  // Accent colors
  static const Color accentGreen = brandGreen;
  static const Color accentAmber = Color(0xFFF59E0B);
  static const Color accentOrange = Color(0xFFFB923C);

  // Filter chips
  static const Color chipSelectedBg = navy;
  static const Color chipUnselectedBg = Colors.white;
}
