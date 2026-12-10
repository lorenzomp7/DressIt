---
description: Ciclo completo con i subagenti architect → developer → qa-tester → reviewer
argument-hint: <compito da fare>
---
Compito: $ARGUMENTS

Esegui il ciclo con i subagenti di `.claude/agents/`, uno alla volta, passando a ognuno l'output del precedente. Tieni separati i quattro ruoli: non saltarne nessuno per fare prima.

1. **architect**: produce il piano. Mostramelo e FERMATI ad aspettare la mia approvazione (o le mie correzioni).
2. **developer**: implementa il piano approvato.
3. **qa-tester**: verifica, aggiunge i test mancanti, segnala i bug.
   Se trova bug nel codice, ripassa al developer con il report (al massimo 2 giri), poi di nuovo al qa-tester.
4. **reviewer**: rivede il diff finale. Se il verdetto è "da correggere", un giro di developer + qa-tester sui punti segnalati, poi di nuovo reviewer (al massimo 1 giro).

Alla fine riassumi: cosa è cambiato, esito di `flutter analyze` e `flutter test`, verdetto del reviewer, cosa resta da provare sul telefono.
Non fare commit, push né avviare workflow: li faccio io dopo aver letto il riepilogo.
