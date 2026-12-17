import 'package:flutter/material.dart';

import '../../weather/cities.dart';

/// Scelta della città dall'elenco dell'app, con ricerca: niente rete. La usano anche i viaggi.
class CityPicker extends StatefulWidget {
  const CityPicker({super.key});

  @override
  State<CityPicker> createState() => _CityPickerState();
}

class _CityPickerState extends State<CityPicker> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final cities = searchCities(_query);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Cerca una città', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: cities.isEmpty
                  ? const Center(child: Text('Nessuna città trovata nell\'elenco.'))
                  : ListView.builder(
                      itemCount: cities.length,
                      itemBuilder: (context, i) => ListTile(
                        title: Text(cities[i].name),
                        onTap: () => Navigator.of(context).pop(cities[i]),
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
