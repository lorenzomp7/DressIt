import 'package:flutter/material.dart';

import 'add.dart';
import 'wardrobe.dart';

/// Le quattro sezioni della barra in basso, come nella versione web: Armadio, Aggiungi, Look, Stylist.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _wardrobe = GlobalKey<WardrobeScreenState>();

  void _select(int i) {
    setState(() => _tab = i);
    // Tornando all'armadio si vedono subito i capi appena aggiunti.
    if (i == 0) _wardrobe.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          WardrobeScreen(key: _wardrobe, onAddFirst: () => _select(1)),
          AddScreen(onOpenWardrobe: () => _select(0)),
          const _Coming(title: 'Look', text: 'I tuoi look salvati e il calendario.'),
          const _Coming(title: 'Stylist', text: 'Le proposte di outfit in base al meteo e ai tuoi capi.'),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _select,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.checkroom_outlined), selectedIcon: Icon(Icons.checkroom), label: 'Armadio'),
          NavigationDestination(icon: Icon(Icons.photo_camera_outlined), selectedIcon: Icon(Icons.photo_camera), label: 'Aggiungi'),
          NavigationDestination(icon: Icon(Icons.layers_outlined), selectedIcon: Icon(Icons.layers), label: 'Look'),
          NavigationDestination(icon: Icon(Icons.auto_awesome_outlined), selectedIcon: Icon(Icons.auto_awesome), label: 'Stylist'),
        ],
      ),
    );
  }
}

/// Sezione non ancora portata dalla versione web.
class _Coming extends StatelessWidget {
  const _Coming({required this.title, required this.text});
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(text, style: TextStyle(color: muted)),
            const SizedBox(height: 16),
            Text('In arrivo nella prossima versione dell\'app.', style: TextStyle(color: muted)),
          ],
        ),
      ),
    );
  }
}
