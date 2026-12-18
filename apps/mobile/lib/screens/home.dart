import 'package:flutter/material.dart';

import '../app.dart';
import 'add.dart';
import 'looks.dart';
import 'stylist.dart';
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
  final _looks = GlobalKey<LooksScreenState>();
  final _stylist = GlobalKey<StylistScreenState>();

  void _select(int i) {
    setState(() => _tab = i);
    // Tornando all'armadio o allo stylist si vedono subito i capi appena aggiunti.
    if (i == 0) _wardrobe.currentState?.reload();
    // I look si rileggono: ne può essere stato salvato uno dallo stylist, o un capo può essere sparito.
    if (i == 2) _looks.currentState?.reload();
    if (i == 3) _stylist.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          WardrobeScreen(key: _wardrobe, onAddFirst: () => _select(1), onOpenStylist: () => _select(3)),
          AddScreen(onOpenWardrobe: () => _select(0), labeler: ServicesScope.maybeOf(context)?.labeler),
          LooksScreen(key: _looks),
          StylistScreen(key: _stylist, startsHidden: true, onAddItems: () => _select(1)),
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
