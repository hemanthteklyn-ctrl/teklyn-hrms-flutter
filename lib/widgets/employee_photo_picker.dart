import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../config/app_colors.dart';
import '../models/picked_photo.dart';

/// Employee photograph selection card with cross-platform preview and validation.
class EmployeePhotoPicker extends StatelessWidget {
  const EmployeePhotoPicker({
    super.key,
    required this.photo,
    required this.isPicking,
    required this.isBusy,
    required this.onPickSource,
    required this.onRemove,
    this.errorText,
  });

  final PickedPhoto? photo;
  final bool isPicking;
  final bool isBusy;
  final ValueChanged<ImageSource> onPickSource;
  final VoidCallback onRemove;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasError = errorText != null && errorText!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Employee Photograph *',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.inputDecorationTheme.fillColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: hasError
                  ? AppColors.crimsonError
                  : (photo != null
                        ? AppColors.tealSuccess.withValues(alpha: 0.5)
                        : theme.colorScheme.outline),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.colorScheme.outline),
                ),
                clipBehavior: Clip.antiAlias,
                child: photo != null
                    ? Image.memory(
                        photo!.bytes,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.badge_outlined,
                          size: 32,
                          color: theme.colorScheme.primary,
                        ),
                      )
                    : Icon(
                        Icons.person_outline_rounded,
                        size: 34,
                        color: theme.colorScheme.primary,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      photo != null
                          ? photo!.fileName
                          : 'Upload passport-style employee photo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      photo != null
                          ? '${photo!.formattedSize} • ${photo!.extension.toUpperCase()} • Ready for private upload'
                          : 'JPG, PNG, or WEBP • Max 2 MB • Private bucket',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: (isBusy || isPicking)
                              ? null
                              : () => onPickSource(ImageSource.gallery),
                          icon: isPicking
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.photo_library_outlined,
                                  size: 16,
                                ),
                          label: Text(
                            photo == null ? 'Choose Photo' : 'Replace',
                          ),
                        ),
                        if (!kIsWeb)
                          OutlinedButton.icon(
                            onPressed: (isBusy || isPicking)
                                ? null
                                : () => onPickSource(ImageSource.camera),
                            icon: const Icon(
                              Icons.photo_camera_outlined,
                              size: 16,
                            ),
                            label: const Text('Camera'),
                          ),
                        if (photo != null)
                          TextButton.icon(
                            onPressed: isBusy ? null : onRemove,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: AppColors.crimsonError,
                            ),
                            label: const Text(
                              'Remove',
                              style: TextStyle(color: AppColors.crimsonError),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              errorText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.crimsonError,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
