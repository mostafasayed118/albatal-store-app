part of '../../pages/admin_instapay_reviews_page.dart';

/// "no file / could not load" placeholder.
final class _ProofThumbnail extends StatefulWidget {
  const _ProofThumbnail({required this.proof, required this.repository});

  final InstapayProof proof;
  final AdminInstapayPort? repository;

  @override
  State<_ProofThumbnail> createState() => _ProofThumbnailState();
}

class _ProofThumbnailState extends State<_ProofThumbnail> {
  Future<Result<String>>? _url;

  @override
  void initState() {
    super.initState();
    _mintUrl();
  }

  @override
  void didUpdateWidget(covariant _ProofThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A row keeps its proof id while the queue refreshes, but a re-submitted
    // proof changes the path; mint a new URL rather than show a stale image.
    if (oldWidget.proof.proofId != widget.proof.proofId ||
        oldWidget.proof.storagePath != widget.proof.storagePath) {
      _mintUrl();
    }
  }

  /// Mints the signed URL once per proof/path, never from [build] — the
  /// repository call hits Supabase Storage and must stay out of the build
  /// phase.
  void _mintUrl() {
    final repo = widget.repository;
    if (!widget.proof.hasProofFile || repo == null) {
      _url = null;
      return;
    }
    _url = repo.signedProofUrl(widget.proof.storagePath);
  }

  void _retry() => setState(_mintUrl);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final url = _url;
    if (url == null) {
      return _Placeholder(
        icon: Icons.receipt_long_outlined,
        tooltip: l.adminInstapayProofMissing,
        semanticLabel: l.adminInstapayProofMissing,
      );
    }
    return SizedBox(
      height: 72,
      width: 72,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: FutureBuilder<Result<String>>(
          future: url,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const _Placeholder(loading: true);
            }
            final result = snapshot.data;
            final url = result is Success<String> ? result.value : null;
            if (url == null) {
              return Semantics(
                button: true,
                label: l.retry,
                child: Tooltip(
                  message: l.retry,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _retry,
                    child:
                        const _Placeholder(icon: Icons.broken_image_outlined),
                  ),
                ),
              );
            }
            return Image.network(
              url,
              fit: BoxFit.cover,
              cacheWidth: 144,
              cacheHeight: 144,
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : const _Placeholder(loading: true),
              errorBuilder: (context, error, stackTrace) => _Placeholder(
                icon: Icons.broken_image_outlined,
                tooltip: l.adminInstapayProofMissing,
              ),
            );
          },
        ),
      ),
    );
  }
}

final class _Placeholder extends StatelessWidget {
  const _Placeholder({
    this.icon,
    this.tooltip,
    this.semanticLabel,
    this.loading = false,
  });

  final IconData? icon;
  final String? tooltip;
  final String? semanticLabel;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final child = Container(
      height: 72,
      width: 72,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: loading
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              icon ?? Icons.image_outlined,
              color: scheme.onSurfaceVariant,
            ),
    );
    if (tooltip == null) return child;
    return Tooltip(
      message: tooltip!,
      child: Semantics(label: semanticLabel, child: child),
    );
  }
}

/// Review failures are feature-coded; the only one with dedicated local copy
/// is the admin gate. Everything else ("already reviewed", "payment no longer
/// pending", transport) collapses to the retry copy — the refreshed queue
/// shows the current truth.
String _reviewFailureText(BuildContext context, String? code) {
  final l = context.l10n;
  return code == kAdminInstapayAccessDenied
      ? l.adminFailureAccessDenied
      : l.adminInstapayReviewFailed;
}

/// Resolves the queue-load failure: the feature's own code localizes to the
/// queue title, any shared code goes through [failureText], and only the
/// remaining server prose is shown verbatim.
String _loadFailureText(BuildContext context, String? code, String? message) {
  final l = context.l10n;
  if (code == kAdminInstapayLoadFailed) return l.adminInstapayLoadFailed;
  return failureText(
    l,
    code: code,
    message: message,
    fallback: l.adminInstapayLoadFailed,
  );
}
