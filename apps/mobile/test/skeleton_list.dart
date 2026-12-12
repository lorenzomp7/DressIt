// Elenco condiviso dei test sulle sagome di caricamento: etichetta annunciata e sagoma.
import 'package:dressit/widgets/loading_skeleton.dart';
import 'package:flutter/material.dart';

const allSkeletons = <(String, Widget)>[
  ('Caricamento armadio', WardrobeLoadingSkeleton()),
  ('Caricamento statistiche', StatsLoadingSkeleton()),
  ('Caricamento capi', WornTodayLoadingSkeleton()),
  ('Caricamento capo', ItemLoadingSkeleton()),
  ('Caricamento settimana', WeekPlanLoadingSkeleton()),
  ('Caricamento dei look', LooksLoadingSkeleton()),
  ('Caricamento del look', LookLoadingSkeleton()),
  ('Caricamento proposta', StylistProposalSkeleton()),
];
