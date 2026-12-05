# PowerShell MCP Windows

Version : 0.1.8  
Dernière mise à jour : 2026-12-05 15:15:28 (Europe/Paris)

Serveur MCP de maintenance Windows, indépendant de Nabouna-MCP. Il expose une capacité volontairement générale : exécuter un script PowerShell arbitraire avec les droits du processus qui héberge le serveur.

Le transport distant repose sur **OpenAI Secure MCP Tunnel** et le client officiel `tunnel-client`.

> **Statut : pré-lancement — validation sur une installation réelle en cours.** La CI Windows couvre les tests automatisés et des simulations locales. L'autorisation d'une vraie clé runtime, l'association du tunnel à l'espace de travail ChatGPT et la connexion réelle depuis un PC doivent encore être vérifiées par l'utilisateur.

## Fonctionnalités

- Installation guidée avec `Setup.cmd`.
- Démarrage du tunnel et du serveur MCP avec `Start.cmd`.
- Saisie masquée par astérisques de l'identifiant de tunnel et de la clé runtime.
- Protection locale de la clé runtime par DPAPI CurrentUser.
- Exécution de scripts PowerShell via l'outil MCP `powershell_execute`.
- Délai maximal configurable et sortie bornée à 4 Mio.
- Propagation du code de sortie des commandes natives Windows.
- Arrêt confirmé de l'arbre de processus PowerShell en cas de timeout ou de sortie excessive.

## Architecture

- `tunnel-client` utilise un identifiant de tunnel OpenAI dédié à ce serveur.
- `tunnel-client` lance le serveur MCP en stdio comme processus enfant.
- Le lanceur Windows démarre `tunnel-client` avec élévation UAC ; le serveur MCP et les commandes PowerShell héritent donc du jeton administrateur.
- Le serveur principal Namesia/Nabouna conserve son propre tunnel et son propre processus.
- Les secrets restent hors du dépôt. La clé runtime est protégée par DPAPI CurrentUser et chargée dans `CONTROL_PLANE_API_KEY` au démarrage ; le serveur MCP retire ensuite cette variable de son propre environnement avant de recevoir des appels, pour ne pas la transmettre aux commandes PowerShell.

## Prérequis

- Windows 10/11.
- Node.js 22 ou supérieur, avec npm accessible dans le `PATH`.
- Un tunnel OpenAI distinct, créé dans [les paramètres des tunnels OpenAI](https://platform.openai.com/settings/organization/tunnels).
- Une clé runtime disposant de Tunnels Read + Use pour ce tunnel.
- Droits Windows permettant l'élévation UAC.

## Installation initiale

1. Cloner ce dépôt sur le PC, par exemple dans `C:\dev\projects\PowerShell-MCP-Windows`.
2. Créer un nouveau tunnel dans Platform. **Ne pas réutiliser l'identifiant du tunnel de Nabouna-MCP** : les deux serveurs doivent pouvoir tomber et redémarrer indépendamment.
3. Depuis le dossier du dépôt, lancer `Setup.cmd`.
4. Accepter l'élévation UAC et attendre la fin du processus élevé : son code de sortie est retransmis au lanceur initial.
5. Le programme vérifie Node.js et résout la commande `npm` telle qu'elle est exposée dans le `PATH` (par exemple `npm.exe` ou `npm.cmd`), puis installe les dépendances avec `npm ci` pour respecter strictement le verrou npm.
6. Il télécharge la dernière version Windows officielle de `tunnel-client` depuis les releases OpenAI et vérifie son SHA-256 à partir des métadonnées de release.
7. L'archive est extraite avec `System.IO.Compression.ZipFile`. Les fichiers temporaires sont nettoyés même en cas d'échec et le binaire installé est remplacé seulement après vérification.
8. Il demande l'identifiant du nouveau tunnel et la clé runtime avec un masquage par astérisques (`*`). Le retour arrière efface aussi le dernier astérisque ; aucune valeur n'est affichée en clair.
9. La clé est conservée temporairement en `SecureString`, puis chiffrée avec l'API DPAPI .NET (`ProtectedData`, portée `CurrentUser`). Le fichier temporaire protégé est remplacé atomiquement et le secret en mémoire est libéré à la fin du parcours.
10. La configuration locale est écrite dans un fichier temporaire puis remplacée en une seule opération.
11. Les chemins de Node.js et du serveur MCP sont convertis en séparateurs `/` avant de construire la commande stdio citée, afin que l'analyse de commande du client ne traite pas les antislashs Windows comme des caractères d'échappement.
12. Le profil `powershell-recovery` est créé puis contrôlé avec `tunnel-client doctor`. Les codes de sortie sont vérifiés explicitement ; une erreur interrompt l'installation.

Les scripts PowerShell sont enregistrés en UTF-8 avec BOM et les lanceurs activent la page de codes UTF-8 afin de préserver les accents dans Windows PowerShell et l'invite de commandes.

## Démarrage

Double-cliquer sur `Start.cmd`.

Le lanceur :
- demande l'élévation UAC si nécessaire et attend la fin du processus élevé ;
- valide le tunnel ID et le profil dans la configuration locale ;
- déchiffre la clé avec DPAPI dans le contexte du compte Windows courant ;
- la fournit au processus via `CONTROL_PLANE_API_KEY` ;
- vérifie le profil ;
- démarre `tunnel-client` au premier plan.

Garder la fenêtre ouverte. Pour arrêter le tunnel et le serveur MCP, fermer le processus avec `Ctrl+C`.

## Outil MCP exposé

### `powershell_execute`

Paramètres :
- `script` : script PowerShell complet à exécuter.
- `workingDirectory` : dossier de travail facultatif.
- `timeoutSeconds` : délai d'attente de 1 à 100 secondes (90 par défaut).

Aucune liste blanche de commandes n'est appliquée. Les commandes s'exécutent avec les privilèges du processus MCP. Pour les tâches plus longues que le délai MCP, lancer un processus détaché avec `Start-Process -PassThru`, puis le suivre séparément.

La sortie est limitée à 4 Mio par appel afin de préserver le canal MCP ; cela ne limite pas les opérations exécutées. Les dépassements de délai ou de sortie déclenchent l'arrêt de l'arbre de processus PowerShell. Le résultat attend la fin de la demande d'arrêt et expose une éventuelle erreur de terminaison. Les codes de sortie des commandes natives sont propagés à l'appel MCP.

## Sécurité opérationnelle

**Ce serveur donne un contrôle administrateur complet de la machine lorsqu'il est lancé avec élévation.** Toute personne autorisée à appeler son tunnel peut potentiellement lire, modifier ou supprimer les données accessibles au compte administrateur.

- Associer le tunnel uniquement à l'espace de travail ChatGPT voulu.
- Accorder Tunnels Read + Use uniquement aux personnes qui doivent réellement administrer ce PC.
- Ne jamais publier un endpoint HTTP public pour ce serveur.
- Ne jamais committer la clé runtime, les profils locaux ou les fichiers DPAPI.
- La clé runtime OpenAI est distincte de toute clé API de modèle. Pendant sa saisie initiale, seuls des astérisques sont affichés ; la valeur réelle ne l'est jamais.

## Maintenance et sécurité automatisées

Le dépôt utilise plusieurs contrôles complémentaires :

- **Dependabot** vérifie chaque jour à 03:00 (Europe/Paris) les dépendances npm et les actions GitHub. Les mises à jour majeures, mineures et correctives sont regroupées pour limiter le nombre de PR.
- **CI Windows** analyse les scripts PowerShell avec PSScriptAnalyzer 1.25.0 (version épinglée), vérifie leur syntaxe et leur encodage UTF-8 avec BOM, exécute les simulations et les tests MCP, puis lance `npm audit --audit-level=high` et Dependency Review sur les PR. Tous les diagnostics Error et Warning bloquent la CI, sauf 12 occurrences console existantes explicitement autorisées par fichier et numéro de ligne ; toute nouvelle occurrence est bloquante.
- **CodeQL** analyse le code JavaScript/TypeScript sur les PR, les changements de `main` et chaque semaine.

Une mise à jour Dependabot n'est jamais considérée comme validée avant la réussite de la CI sur son SHA exact. Les mises à jour majeures peuvent nécessiter une adaptation du code ; elles ne sont pas fusionnées automatiquement.

## Dépannage

Dans la fenêtre PowerShell, les diagnostics de `tunnel-client` sont affichés. Pour un diagnostic manuel, utiliser :

```powershell
& "$env:LOCALAPPDATA\PowerShell-MCP-Windows\bin\tunnel-client.exe" doctor --profile powershell-recovery --explain
```

Si le tunnel n'est pas visible dans ChatGPT, vérifier son association à l'espace de travail ChatGPT cible et les droits Tunnels Read + Use.

## Développement

```powershell
npm ci
npm run check
npm test
npm audit --audit-level=high
```

La CI Windows vérifie notamment :
- l'analyse statique PSScriptAnalyzer 1.25.0 sur les scripts d'installation, de démarrage, le module et les tests d'intégration ;
- le masquage des deux saisies, le collage simulé et le retour arrière ;
- le chiffrement/déchiffrement DPAPI réel sur le runner et le rejet d'un fichier corrompu ;
- l'intégrité SHA-256 et l'extraction d'une archive ZIP de test ;
- les arguments réellement reçus par un faux processus `tunnel-client`, y compris les chemins avec espaces ;
- les erreurs de `init`, `doctor`, `run` et l'absence de l'exécutable ;
- la négociation MCP stdio, la découverte de l'outil et l'exécution PowerShell réelle ;
- la propagation des codes de sortie natifs, la sortie Unicode et l'arrêt des processus enfants après timeout.

Les identifiants et clés utilisés dans ces simulations sont fictifs. La CI ne peut pas vérifier l'autorisation d'une vraie clé runtime auprès d'OpenAI ni l'association du tunnel au bon espace de travail. Elle vérifie en revanche le comportement local et la propagation des erreurs. Le serveur n'est pas déployé par GitHub Actions : il est lancé sur le PC propriétaire.

## Contribuer et obtenir de l'aide

Les contributions sont ouvertes et les demandes de fusion sont soumises à la revue du mainteneur. Consultez :
- [Contribuer](CONTRIBUTING.md)
- [Signaler une vulnérabilité](SECURITY.md)
- [Code de conduite](CODE_OF_CONDUCT.md)
- [Obtenir de l'aide](SUPPORT.md)
- [Journal des modifications](CHANGELOG.md)
- [Licences des dépendances tierces](THIRD_PARTY_NOTICES.md)

## Licence et indépendance

Ce dépôt est distribué sous licence [MIT](LICENSE). Les dépendances tierces restent soumises à leurs propres licences.

Ce projet est indépendant d'OpenAI. Il n'est ni développé, ni approuvé, ni maintenu par OpenAI. OpenAI et les noms de ses produits sont des marques de leurs propriétaires respectifs.

Le champ `private: true` de `package.json` empêche la publication accidentelle du paquet sur npm ; il ne modifie pas la visibilité publique de ce dépôt GitHub.
