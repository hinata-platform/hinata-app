part of 'connect_repo_wizard.dart';

class _CardButton extends StatelessWidget {
  const _CardButton({required this.child, required this.onTap});

  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // The card's own text names the control and merges into this node.
    return Semantics(
      button: true,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          child: Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              border: Border.all(color: AppColors.hairline),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _OwnerItem extends StatelessWidget {
  const _OwnerItem({
    required this.owner,
    required this.provider,
    required this.selected,
    required this.onTap,
  });

  final GitOwner owner;
  final GitProvider provider;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return _ListItem(
      selected: selected,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: providerBrand(provider),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              owner.name.length >= 2
                  ? owner.name.substring(0, 2).toUpperCase()
                  : owner.name.toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: AppType.label,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  owner.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  context.t(
                    'git.connect.ownerMeta',
                    variables: {
                      'kind': owner.kind,
                      'count': '${owner.repos}',
                      'unit': '${provider.unit}s',
                    },
                  ),
                  style: TextStyle(
                    fontSize: AppType.caption,
                    color: AppColors.inkFaint,
                  ),
                ),
              ],
            ),
          ),
          Icon(forwardChevron(context), size: 18, color: AppColors.accentInk),
        ],
      ),
    );
  }
}

/// One repo in the repo step's inset list: a check circle for the
/// multi-select, the name with its language and age underneath, and the
/// visibility. A repo that is linked already reads "Connected" and cannot be
/// picked again. At least 50 points tall, inside the 44-point minimum.
class _RepoItem extends StatelessWidget {
  const _RepoItem({
    super.key,
    required this.repo,
    required this.owner,
    required this.selected,
    required this.connected,
    required this.onTap,
  });

  final GitRepo repo;
  final GitOwner owner;
  final bool selected;
  final bool connected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (repo.lang != null) repo.lang!,
      if (repo.updated != null)
        context.t(
          'git.connect.updatedAgo',
          variables: {'ago': '${repo.updated}'},
        ),
    ].join(' · ');
    return Semantics(
      button: !connected,
      checked: connected ? null : selected,
      enabled: onTap != null,
      child: Material(
        color: selected ? AppColors.accentSoft : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      connected
                          ? LucideIcons.link
                          : selected
                          ? LucideIcons.circleCheck
                          : LucideIcons.circle,
                      size: 20,
                      color: connected
                          ? AppColors.inkFaint
                          : selected
                          ? AppColors.accentInk
                          : AppColors.hairline,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${owner.name}/',
                                style: TextStyle(
                                  color: AppColors.inkFaint,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              TextSpan(text: repo.name),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.label,
                            fontWeight: FontWeight.w600,
                            color: connected
                                ? AppColors.inkSoft
                                : AppColors.ink,
                          ),
                        ),
                        if (meta.isNotEmpty)
                          Row(
                            children: [
                              if (repo.langColor != null) ...[
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: _hexColor(repo.langColor!),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ],
                              Flexible(
                                child: Text(
                                  meta,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppType.caption,
                                    color: AppColors.inkFaint,
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    connected
                        ? context.t('git.connect.alreadyConnected')
                        : repo.isPrivate
                        ? context.t('git.connect.private')
                        : context.t('git.connect.public'),
                    style: TextStyle(
                      fontSize: AppType.caption,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkFaint,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ListItem extends StatelessWidget {
  const _ListItem({
    required this.child,
    required this.selected,
    required this.onTap,
  });

  final Widget child;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.accentSoft : AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              border: Border.all(
                color: selected ? AppColors.accent : AppColors.hairline,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      ),
      icon: busy
          ? SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            )
          : Icon(icon, size: 15),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

Color _hexColor(String hex) {
  final cleaned = hex.replaceAll('#', '');
  final value = int.tryParse(cleaned, radix: 16) ?? 0x999999;
  return Color(0xFF000000 | value);
}
