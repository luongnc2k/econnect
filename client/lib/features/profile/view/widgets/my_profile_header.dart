import 'dart:io';

import 'package:client/core/localization/app_language.dart';
import 'package:client/core/utils/backend_asset_url.dart';
import 'package:client/features/auth/model/user_model.dart';
import 'package:client/features/profile/model/teacher_my_profile_model.dart';
import 'package:flutter/material.dart';

class MyProfileHeader extends StatelessWidget {
  final UserModel profile;
  final VoidCallback? onEditAvatar;
  final bool isUploadingAvatar;

  const MyProfileHeader({
    super.key,
    required this.profile,
    this.onEditAvatar,
    this.isUploadingAvatar = false,
  });

  bool _isNetworkUrl(String value) {
    return value.startsWith('http://') || value.startsWith('https://');
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(Localizations.localeOf(context).languageCode);
    final avatar = normalizeBackendAssetUrl(profile.avatarUrl).trim();
    final hasAvatar = avatar.isNotEmpty;

    ImageProvider? imageProvider;
    if (hasAvatar) {
      if (_isNetworkUrl(avatar)) {
        imageProvider = NetworkImage(avatar);
      } else {
        imageProvider = FileImage(File(avatar));
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Theme.of(context).colorScheme.primaryContainer,
      ),
      child: Column(
        children: [
          Stack(
            children: [
              CircleAvatar(
                radius: 56,
                backgroundImage: imageProvider,
                child: !hasAvatar ? const Icon(Icons.person, size: 62) : null,
              ),
              if (onEditAvatar != null)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: InkWell(
                    onTap: isUploadingAvatar ? null : onEditAvatar,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.surface,
                          width: 3,
                        ),
                      ),
                      child: isUploadingAvatar
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              Icons.camera_alt,
                              size: 18,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            profile.fullName,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(
                label: Text(
                  profile.role == 'teacher'
                      ? strings.teacherRole
                      : strings.studentRole,
                ),
              ),
              if (profile is TeacherMyProfileModel)
                Chip(
                  avatar: const Icon(Icons.star, size: 18, color: Colors.amber),
                  label: Text(
                    strings.ratingText(
                      (profile as TeacherMyProfileModel).rating,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
