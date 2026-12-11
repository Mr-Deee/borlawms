import 'package:flutter/material.dart';

import '../../services/account.dart';
import '../../theme/borla_theme.dart';
import '../../ui/kit.dart';
import 'setup_wizard.dart';

/// "What do you do with Borla?" – four partner types, each with a short
/// explanation of how the service works for them.
class AccountTypeScreen extends StatefulWidget {
  const AccountTypeScreen({super.key});

  @override
  State<AccountTypeScreen> createState() => _AccountTypeScreenState();
}

const _how = <PartnerType, List<String>>{
  PartnerType.collector: [
    'Tell us your vehicle and the bin sizes you can carry.',
    'Go online – customers near you are matched to you first.',
    'Accept, drive there, empty the bin, confirm payment. Each job lands in Earnings.',
  ],
  PartnerType.recycler: [
    'Register your company (or join one with a picker code).',
    'See recyclables customers list near you and accept the ones you want.',
    'On site: photo, weigh, agree the amount, done. Add pickers and trucks any time.',
  ],
  PartnerType.binSeller: [
    'Add your outlets so customers know where to buy.',
    'List each bin you sell – from bags to 660 L – with a price and stock.',
    'Orders arrive in the app; confirm, deliver and mark paid.',
  ],
  PartnerType.fleet: [
    'Add your tricycles and trucks.',
    'Attach a driver with an invite code – or switch on "Borla, find a driver".',
    'Watch every vehicle\'s pickups and earnings in one dashboard.',
  ],
};

class _AccountTypeScreenState extends State<AccountTypeScreen> {
  PartnerType? _open;

  @override
  Widget build(BuildContext context) {
    return BorlaPage(
      title: 'How will you\nwork with Borla?',
      subtitle: 'Pick one. You can add a fleet or team later from your dashboard.',
      showBack: Navigator.of(context).canPop(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
        children: [
          for (var i = 0; i < PartnerType.values.length; i++)
            Stagger(
              index: i,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _TypeCard(
                  type: PartnerType.values[i],
                  open: _open == PartnerType.values[i],
                  onToggle: () => setState(
                      () => _open = _open == PartnerType.values[i] ? null : PartnerType.values[i]),
                  onPick: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => SetupWizard(type: PartnerType.values[i])),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({required this.type, required this.open, required this.onToggle, required this.onPick});
  final PartnerType type;
  final bool open;
  final VoidCallback onToggle;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      decoration: BoxDecoration(
        color: open ? BorlaColors.ink : Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: open ? type.color : BorlaColors.line, width: open ? 2 : 1),
      ),
      child: Column(
        children: [
          Pressable(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: open ? BorlaColors.khaki : type.color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Icon(type.icon, color: open ? BorlaColors.ink : type.color, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(type.title,
                            style: TextStyle(
                                fontFamily: BorlaText.display,
                                fontWeight: FontWeight.w800,
                                fontSize: 19,
                                color: open ? Colors.white : BorlaColors.ink)),
                        const SizedBox(height: 4),
                        Text(type.pitch,
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: open ? Colors.white70 : BorlaColors.slate)),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 260),
                    child: Icon(Icons.expand_more_rounded, color: open ? Colors.white : BorlaColors.slate),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Divider(color: Colors.white12),
                        const SizedBox(height: 6),
                        const Text('HOW IT WORKS',
                            style: TextStyle(
                                color: BorlaColors.khaki, fontSize: 10.5, letterSpacing: 1.4, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        for (var i = 0; i < _how[type]!.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${i + 1}',
                                  style: const TextStyle(
                                      fontFamily: BorlaText.display,
                                      fontWeight: FontWeight.w800,
                                      color: BorlaColors.khaki,
                                      fontSize: 15)),
                              const SizedBox(width: 10),
                              Expanded(
                                  child: Text(_how[type]![i],
                                      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4))),
                            ]),
                          ),
                        const SizedBox(height: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: BorlaColors.khaki, foregroundColor: BorlaColors.ink),
                          onPressed: onPick,
                          child: Text('Continue as ${type.title.toLowerCase()}'),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
