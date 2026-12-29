import 'package:flutter/material.dart';
import 'package:workout_app/config/theme/instrument_theme.dart';
import 'package:workout_app/l10n/app_localizations.dart';
import 'package:workout_app/services/instrument_haptics.dart';
import 'package:workout_app/widgets/instrument_modal.dart';

class ReviewFormDialog extends StatefulWidget {
  final int linkId;
  final String coachName;
  final int initialRating;
  final String? initialComment;
  final Future<void> Function(int linkId, int rating, String? comment) onSubmit;

  const ReviewFormDialog({
    super.key,
    required this.linkId,
    required this.coachName,
    this.initialRating = 0,
    this.initialComment,
    required this.onSubmit,
  });

  @override
  State<ReviewFormDialog> createState() => _ReviewFormDialogState();
}

class _ReviewFormDialogState extends State<ReviewFormDialog> {
  late int _rating;
  late final TextEditingController _commentController;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _rating = widget.initialRating;
    _commentController = TextEditingController(text: widget.initialComment ?? '');
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final instrument = InstrumentTheme.of(context);
    final scheme = Theme.of(context).colorScheme;

    return InstrumentDialog(
      eyebrow: 'COACH REVIEW',
      title: 'Review ${widget.coachName}',
      accentColor: instrument.stormAura,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.reviewRatingHeader, style: InstrumentTheme.microLabel(context)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 2,
            runSpacing: 2,
            children: List.generate(5, (index) {
              final selected = index < _rating;
              return ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: IconButton(
                  tooltip: 'Rate ${index + 1} stars',
                  icon: Icon(
                    selected ? Icons.star_rounded : Icons.star_border_rounded,
                    color: selected
                        ? instrument.stormAura
                        : scheme.outlineVariant,
                    size: 28,
                  ),
                  onPressed: _isSubmitting
                      ? null
                      : () {
                          InstrumentHaptics.instance.starRated(index + 1);
                          setState(() {
                            _rating = index + 1;
                          });
                        },
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          Text(l10n.reviewCommentHeader, style: InstrumentTheme.microLabel(context)),
          const SizedBox(height: 8),
          TextField(
            controller: _commentController,
            enabled: !_isSubmitting,
            maxLines: 3,
            maxLength: 5000,
            decoration: InstrumentTheme.inputDecoration(
              context,
              hintText: l10n.reviewShareExperienceHint,
              radius: 12,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
        ],
      ),
      actions: [
        InstrumentActionButton(
          label: l10n.cancel,
          variant: InstrumentActionVariant.secondary,
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
        ),
        InstrumentActionButton(
          label: l10n.actionSubmit,
          variant: InstrumentActionVariant.primary,
          accentColor: instrument.stormAura,
          loading: _isSubmitting,
          onPressed: _rating == 0 || _isSubmitting ? null : _handleSubmit,
        ),
      ],
    );
  }

  Future<void> _handleSubmit() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _isSubmitting = true;
    });

    try {
      await widget.onSubmit(
        widget.linkId,
        _rating,
        _commentController.text.trim().isEmpty
            ? null
            : _commentController.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.reviewSubmittedSuccess)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.reviewSubmitFailed(e.toString()))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }
}
