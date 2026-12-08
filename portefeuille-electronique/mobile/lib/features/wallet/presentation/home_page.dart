import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/app_prefs.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../transactions/domain/month_summary.dart';
import '../../transactions/domain/recent_beneficiary.dart';
import '../../transactions/presentation/transactions_providers.dart';
import '../../transactions/presentation/widgets/transaction_tile.dart';
import '../data/wallet_repository.dart';
import 'balance_card.dart';

/// Masquage du solde (bouton œil), mémorisé entre les lancements.
class BalanceHiddenNotifier extends Notifier<bool> {
  @override
  bool build() {
    Future<void>.microtask(_load);
    return false;
  }

  Future<void> _load() async {
    final hidden = await ref.read(appPrefsProvider).isBalanceHidden();
    state = hidden;
  }

  Future<void> toggle() async {
    final next = !state;
    state = next;
    await ref.read(appPrefsProvider).setBalanceHidden(next);
  }
}

final balanceHiddenProvider =
    NotifierProvider<BalanceHiddenNotifier, bool>(BalanceHiddenNotifier.new);

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).user;
    final wallet = ref.watch(walletProvider);
    final recent = ref.watch(recentTransactionsProvider);
    final month = ref.watch(monthTransactionsProvider);
    final beneficiaries = ref.watch(recentBeneficiariesProvider);
    final hidden = ref.watch(balanceHiddenProvider);

    final balanceView = BalanceView(
      data: wallet.valueOrNull,
      loading: wallet.isLoading,
      errorMessage: wallet.hasError
          ? (wallet.error is ApiException
              ? (wallet.error! as ApiException).message
              : null)
          : null,
    );

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(walletProvider);
            ref.invalidate(recentTransactionsProvider);
            ref.invalidate(monthTransactionsProvider);
            ref.invalidate(recentBeneficiariesProvider);
            try {
              await Future.wait<void>(<Future<void>>[
                ref.read(walletProvider.future),
                ref.read(recentTransactionsProvider.future),
              ]);
            } catch (_) {}
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Semantics(
                header: true,
                child: Text(
                  'Bonjour${user == null || user.firstName.isEmpty ? '' : ', ${user.firstName}'}',
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Votre portefeuille',
                style: TextStyle(color: AppColors.mist),
              ),
              const SizedBox(height: 16),
              BalanceCard(
                wallet: balanceView,
                hidden: hidden,
                onToggle: () =>
                    ref.read(balanceHiddenProvider.notifier).toggle(),
                onRetry: () => ref.invalidate(walletProvider),
              ),
              const SizedBox(height: 20),
              const _QuickActionsGrid(),
              const SizedBox(height: 20),
              _MonthCard(
                summary: month,
                hidden: hidden,
                onRetry: () => ref.invalidate(monthTransactionsProvider),
              ),
              beneficiaries.maybeWhen(
                data: (list) => list.isEmpty
                    ? const SizedBox.shrink()
                    : _BeneficiariesSection(items: list),
                orElse: () => const SizedBox.shrink(),
              ),
              const SizedBox(height: 24),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: const Text(
                        'Dernières opérations',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  TextButton(
                    style:
                        TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: () => context.go('/history'),
                    child: const Text('Voir tout'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              recent.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: LoadingView(),
                ),
                error: (e, _) => SizedBox(
                  height: 200,
                  child: ErrorView.from(
                    e,
                    onRetry: () => ref.invalidate(recentTransactionsProvider),
                  ),
                ),
                data: (items) {
                  if (items.isEmpty) {
                    return const SizedBox(
                      height: 200,
                      child: EmptyView(
                        icon: Icons.receipt_long_outlined,
                        title: 'Aucune opération',
                        message: 'Rechargez votre portefeuille pour commencer.',
                      ),
                    );
                  }
                  return Column(
                    children: <Widget>[
                      for (final t in items) ...<Widget>[
                        TransactionTile(transaction: t),
                        const SizedBox(height: 10),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Actions rapides en grille : Recharger, Envoyer, Retirer, Recevoir, Historique.
class _QuickActionsGrid extends StatelessWidget {
  const _QuickActionsGrid();

  @override
  Widget build(BuildContext context) {
    final actions = <_QuickAction>[
      _QuickAction(
        icon: Icons.add_circle_outline,
        label: 'Recharger',
        onTap: () => context.push('/recharge'),
      ),
      _QuickAction(
        icon: Icons.north_east,
        label: 'Envoyer',
        onTap: () => context.push('/transfer'),
      ),
      _QuickAction(
        icon: Icons.payments_outlined,
        label: 'Retirer',
        onTap: () => context.push('/withdraw'),
      ),
      _QuickAction(
        icon: Icons.qr_code_2,
        label: 'Recevoir',
        onTap: () => context.push('/receive'),
      ),
      _QuickAction(
        icon: Icons.receipt_long_outlined,
        label: 'Historique',
        onTap: () => context.go('/history'),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 340 ? 5 : 3;
        const spacing = 4.0;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: 8,
          children: <Widget>[
            for (final a in actions) SizedBox(width: width, child: a),
          ],
        );
      },
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 88, minWidth: 48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.mint,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.line),
                ),
                child: Icon(icon, color: AppColors.emerald, size: 26),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bloc « Ce mois-ci » : entrées et sorties.
class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.summary,
    required this.hidden,
    required this.onRetry,
  });

  final AsyncValue<MonthSummary> summary;
  final bool hidden;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            header: true,
            child: const Text(
              'Ce mois-ci',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 12),
          summary.when(
            loading: () => const SizedBox(height: 56, child: LoadingView()),
            error: (e, _) => Row(
              children: <Widget>[
                const Icon(Icons.error_outline,
                    color: AppColors.failedFg, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Résumé du mois indisponible.'),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: onRetry,
                  child: const Text('Réessayer'),
                ),
              ],
            ),
            data: (s) => Row(
              children: <Widget>[
                Expanded(
                  child: _Flow(
                    icon: Icons.south_west,
                    label: 'Entrées',
                    amount: hidden
                        ? Formatters.maskedFcfa()
                        : Formatters.fcfa(s.inflow),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Flow(
                    icon: Icons.north_east,
                    label: 'Sorties',
                    amount: hidden
                        ? Formatters.maskedFcfa()
                        : Formatters.fcfa(s.outflow),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Flow extends StatelessWidget {
  const _Flow({required this.icon, required this.label, required this.amount});

  final IconData icon;
  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$label : $amount',
      excludeSemantics: true,
      child: Row(
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: AppColors.mint,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: AppColors.emerald),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: const TextStyle(color: AppColors.mist, fontSize: 12),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amount,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// « Bénéficiaires récents » : un tap préremplit le transfert.
class _BeneficiariesSection extends StatelessWidget {
  const _BeneficiariesSection({required this.items});

  final List<RecentBeneficiary> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: const Text(
            'Bénéficiaires récents',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final b in items)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: _BeneficiaryChip(beneficiary: b),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BeneficiaryChip extends StatelessWidget {
  const _BeneficiaryChip({required this.beneficiary});

  final RecentBeneficiary beneficiary;

  @override
  Widget build(BuildContext context) {
    final name = beneficiary.displayName;
    void open() => context.push('/transfer', extra: beneficiary.identifier);
    return Semantics(
      button: true,
      label: 'Envoyer de l\'argent à $name',
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: open,
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(minWidth: 72, maxWidth: 96, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                CircleAvatar(
                  radius: 26,
                  backgroundColor: AppColors.mint,
                  child: Text(
                    Formatters.initials(name),
                    style: const TextStyle(
                      color: AppColors.emerald,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
