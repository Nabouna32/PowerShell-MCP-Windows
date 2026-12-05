# PowerShell MCP Windows

Version : 0.1.12  
Dernière mise à jour : 2026-12-05 23:01:13 (Europe/Paris)

Serveur [Model Context Protocol (MCP)](https://modelcontextprotocol.io/) pour exécuter des scripts PowerShell sur un PC Windows à travers **OpenAI Secure MCP Tunnel**.

Ce dépôt est indépendant de Nabouna-MCP. Il utilise son propre identifiant de tunnel et son propre processus.

> [!WARNING]
> **Ce serveur donne accès à l'exécution de scripts PowerShell arbitraires.** Lorsqu'il est lancé avec élévation UAC, les appels MCP disposent des privilèges administrateur du processus. N'accordez l'accès au tunnel qu'à des personnes et à un espace de travail de confiance.

> **État du projet : pré-lancement.** Les tests automatisés et simulations CI sont en place. La validation d'une installation réelle, de la clé runtime et de l'association au bon espace de travail reste à confirmer sur le PC cible.

## Fonctionnalités

- Installation et démarrage guidés avec `Setup.cmd` et `Start.cmd`.
- Choix facultatif du moteur MCP : Windows PowerShell 5.1 ou toute version PowerShell 7 signée par Microsoft à partir de 7.0.0. Setup réutilise par défaut la version 7 compatible la plus récente déjà installée et ne propose pas d'installer une version plus ancienne par-dessus une version plus récente.
- Tunnel sécurisé dédié, sans port entrant à ouvrir sur le PC.
- Clé runtime saisie sans affichage en clair et protégée localement par DPAPI CurrentUser.
- Verrou exclusif local pour empêcher deux installations ou démarrages simultanés sous le même profil Windows.
- Outil MCP `powershell_execute` pour exécuter des scripts PowerShell.
- Délai d'exécution configurable et sortie limitée à 4 Mio par appel.
- Arrêt de l'arbre de processus demandé en cas de timeout ou de dépassement de sortie, avec erreur explicite si Windows ne confirme pas l'arrêt.

## Prérequis

- Windows 10 ou 11.
- Windows PowerShell 5.1 pour l'installation et le démarrage ; PowerShell 7 est facultatif. Toute version PowerShell 7 signée par Microsoft à partir de 7.0.0 est acceptée. Setup privilégie la plus récente des installations compatibles déjà détectées ; si aucune n'existe, il propose 7.6.6 LTS, 7.7.0 stable ou le maintien de 5.1.
- Node.js 22 ou supérieur et npm dans le `PATH`.
- Un tunnel OpenAI dédié et une clé runtime autorisée à l'utiliser.
- Un compte Windows autorisé à effectuer l'élévation UAC.

## Démarrage rapide

1. Cloner le dépôt sur le PC Windows :

   ```powershell
   git clone https://github.com/Nabouna32/PowerShell-MCP-Windows.git
   Set-Location PowerShell-MCP-Windows
   ```
2. Créer un tunnel distinct dans [les paramètres OpenAI](https://platform.openai.com/settings/organization/tunnels). Ne réutilisez pas le tunnel d'un autre serveur.
3. Associer le tunnel à l'organisation Platform et à l'espace de travail ChatGPT cible. La création nécessite Tunnels Read + Manage ; la clé runtime doit avoir Tunnels Read + Use.
4. Lancer `Setup.cmd`, accepter l'élévation UAC et suivre les invites. Setup détecte les installations PowerShell 7 accessibles, sélectionne par défaut la plus récente qui respecte le minimum, et ne propose pas de télécharger une version inférieure. Si aucune version 7 compatible n'est présente, il propose 7.6.6 LTS, 7.7.0 stable ou le maintien de Windows PowerShell 5.1. L'identifiant du tunnel peut être fourni par `CONTROL_PLANE_TUNNEL_ID` ; la clé runtime est toujours demandée dans une invite masquée.
5. Une fois l'installation terminée, lancer `Start.cmd` et garder la fenêtre ouverte.

Pour les détails, les emplacements locaux, les contrôles et le dépannage, consultez le [guide d'installation](docs/INSTALLATION.md).

## Outil MCP

### `powershell_execute`

| Paramètre | Type | Description |
|---|---|---|
| `script` | chaîne obligatoire | Script PowerShell à exécuter. |
| `workingDirectory` | chaîne facultative | Répertoire de travail du processus. |
| `timeoutSeconds` | entier facultatif | Délai de 1 à 100 secondes ; 90 par défaut. |

La sortie standard et la sortie d'erreur sont renvoyées dans le résultat MCP. Un code de sortie non nul, un timeout ou une sortie tronquée est signalé comme une erreur d'exécution.

Aucune liste blanche de commandes n'est appliquée : cette capacité est volontaire et implique que chaque personne autorisée à appeler le tunnel doit être considérée comme autorisée à administrer la machine.

## Documentation

- [Installation, configuration et dépannage](docs/INSTALLATION.md)
- [Guide officiel OpenAI Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)
- [Permissions des tunnels OpenAI](https://github.com/openai/tunnel-client/blob/master/docs/permissions.md)
- [Architecture et limites de confiance](docs/ARCHITECTURE.md)
- [Tests et intégration continue](docs/TESTING.md)
- [Maintenance des workflows et dépendances](docs/MAINTENANCE.md)
- [Contribuer](CONTRIBUTING.md)
- [Politique de sécurité](SECURITY.md)
- [Obtenir de l'aide](SUPPORT.md)
- [Journal des modifications](CHANGELOG.md)
- [Licences des dépendances tierces](THIRD_PARTY_NOTICES.md)

## Licence et indépendance

Ce dépôt est distribué sous licence [MIT](LICENSE). Les dépendances tierces conservent leurs propres licences.

Ce projet est indépendant d'OpenAI. Il n'est ni développé, ni approuvé, ni maintenu par OpenAI. OpenAI et les noms de ses produits sont des marques de leurs propriétaires respectifs.
