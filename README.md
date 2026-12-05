# PowerShell MCP Windows

Version : 0.1.4  
Dernière mise à jour : 2026-12-05 10:47:00 (Europe/Paris)

Serveur MCP de maintenance Windows, indépendant de Nabouna-MCP. Il expose une capacité volontairement générale : exécuter un script PowerShell arbitraire avec les droits du processus qui héberge le serveur.

Le transport distant repose sur **OpenAI Secure MCP Tunnel** et le client officiel `tunnel-client`. Aucun port entrant n'est ouvert sur le PC.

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
4. Accepter l'élévation UAC.
5. Le programme vérifie Node.js et résout la commande `npm` telle qu'elle est exposée dans le `PATH` (par exemple `npm.exe` ou `npm.cmd`), puis installe les dépendances.
6. Il télécharge la dernière version Windows officielle de `tunnel-client` depuis les releases OpenAI et vérifie son SHA-256 à partir des métadonnées de release. Le calcul utilise directement l'API cryptographique .NET pour rester compatible avec Windows PowerShell et PowerShell 7, sans dépendre de la disponibilité de la commande `Get-FileHash`.
7. L'archive est extraite avec `System.IO.Compression.ZipFile` et sa surcharge historique à deux arguments, sans dépendre de l'implémentation interne de `Expand-Archive` ni de la surcharge .NET à trois arguments.
8. Il demande l'identifiant du nouveau tunnel. Pour la clé runtime, il reprend `CONTROL_PLANE_API_KEY` si elle est déjà présente dans l'environnement ; sinon, il la demande une seule fois dans une saisie masquée.
9. La clé est enregistrée chiffrée avec DPAPI pour le compte Windows courant. Elle n'est ni affichée ni enregistrée dans le dépôt.
10. Le profil `powershell-recovery` est créé puis contrôlé avec `tunnel-client doctor`.

Si la variable `CONTROL_PLANE_API_KEY` est déjà définie dans le PowerShell qui lance `Setup.cmd`, le script peut la récupérer directement. Sinon, la saisie masquée n'est nécessaire qu'à la première installation ou après suppression du secret local.

## Démarrage

Double-cliquer sur `Start.cmd`.

Le lanceur :
- demande l'élévation UAC si nécessaire ;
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

La sortie est limitée à 4 Mio par appel afin de préserver le canal MCP ; cela ne limite pas les opérations exécutées. Les dépassements de délai ou de sortie déclenchent l'arrêt de l'arbre de processus PowerShell.

## Sécurité opérationnelle

Ce serveur donne un contrôle administrateur complet de la machine. Toute personne autorisée à appeler son tunnel peut potentiellement lire, modifier ou supprimer les données accessibles au compte administrateur.

- Associer le tunnel uniquement à l'espace de travail ChatGPT voulu.
- Accorder Tunnels Read + Use uniquement aux personnes qui doivent réellement administrer ce PC.
- Ne jamais publier un endpoint HTTP public pour ce serveur.
- Ne jamais committer la clé runtime, les profils locaux ou les fichiers DPAPI.
- La clé runtime OpenAI est distincte de toute clé API de modèle.

## Dépannage

Dans la fenêtre PowerShell, les diagnostics de `tunnel-client` sont affichés. Pour un diagnostic manuel, utiliser :

```powershell
& "$env:LOCALAPPDATA\PowerShell-MCP-Windows\bin\tunnel-client.exe" doctor --profile powershell-recovery --explain
```

Si le tunnel n'est pas visible dans ChatGPT, vérifier son association à l'espace de travail ChatGPT cible et les droits Tunnels Read + Use.

## Développement

```powershell
npm install
npm test
npm run check
```

La CI exécute les contrôles sur un runner Windows. Le serveur n'est pas déployé par GitHub Actions : il est lancé sur le PC propriétaire.
