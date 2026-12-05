# Installation et démarrage

Version : 1.0.0  
Dernière mise à jour : 2026-12-05 15:34:55 (Europe/Paris)

Ce guide décrit l'installation sur un PC Windows. Il complète le [README](../README.md).

## Prérequis

- Windows 10 ou 11, x64 ou ARM64.
- PowerShell 5.1 ou supérieur.
- Node.js 22 ou supérieur ; `node.exe` et `npm` doivent être accessibles dans le `PATH`.
- Un compte Windows autorisé à accepter l'élévation UAC.
- Un tunnel OpenAI dédié à ce serveur et une clé runtime disposant des droits Tunnels Read + Use pour ce tunnel.

Le tunnel doit être distinct de celui de Nabouna-MCP ou de tout autre serveur. Cette séparation permet de redémarrer ou d'arrêter chaque serveur indépendamment.

## Installation initiale

1. Clonez le dépôt dans un dossier local, par exemple `C:\dev\projects\PowerShell-MCP-Windows`.
2. Dans les paramètres de l'organisation OpenAI, créez un nouveau tunnel : [Paramètres des tunnels](https://platform.openai.com/settings/organization/tunnels).
3. Ouvrez le dossier du dépôt et lancez `Setup.cmd`.
4. Acceptez l'élévation UAC. Le lanceur attend la fin du processus élevé et transmet son code de sortie.
5. Le programme vérifie Node.js, puis installe les dépendances verrouillées avec `npm ci`.
6. Il télécharge la dernière version Windows officielle de `tunnel-client` depuis les releases OpenAI et vérifie l'empreinte SHA-256 fournie par les métadonnées de release.
7. Il utilise `CONTROL_PLANE_TUNNEL_ID` si cette variable est définie, sinon il demande l'identifiant du tunnel. La clé runtime est toujours demandée dans une invite masquée ; elle n'est jamais affichée en clair.
8. La clé runtime est protégée avec DPAPI .NET en portée `CurrentUser`. La configuration et le secret sont enregistrés hors du dépôt, dans le profil Windows courant.
9. Le programme crée le profil local `powershell-recovery`, puis vérifie sa configuration avec `tunnel-client doctor`.

En cas d'erreur, l'installation s'arrête avec un message explicite. Corrigez la cause indiquée avant de relancer `Setup.cmd`.

## Démarrage

1. Double-cliquez sur `Start.cmd`.
2. Acceptez l'élévation UAC si elle est demandée.
3. Le lanceur déchiffre la clé DPAPI dans le contexte Windows courant, vérifie la configuration et le profil, puis démarre `tunnel-client`.
4. Gardez la fenêtre ouverte pendant l'utilisation.

Pour arrêter le tunnel et le serveur MCP, utilisez `Ctrl+C` dans cette fenêtre. Le serveur n'est pas installé comme service Windows et ne démarre pas automatiquement au démarrage du PC.

## Emplacements locaux

Les données locales sont stockées dans :

```text
%LOCALAPPDATA%\PowerShell-MCP-Windows\
├── bin\tunnel-client.exe
├── config.json
└── secrets\control-plane-api-key.dpapi
```

Le fichier DPAPI ne peut être déchiffré que par le compte Windows qui l'a créé. Ne le copiez pas vers un autre compte ou une autre machine. Le dossier local ne doit pas être ajouté au dépôt Git ni partagé dans une issue.

## Variable d'environnement facultative

- `CONTROL_PLANE_TUNNEL_ID` : permet de fournir l'identifiant du tunnel à l'installation sans le saisir à l'invite.

La clé runtime est toujours demandée dans l'invite masquée. Ne la placez pas dans une variable d'environnement persistante, une commande, un fichier versionné ou une capture. Elle n'est pas une clé API de modèle et ne doit jamais être communiquée dans le chat, une issue ou une demande de fusion.

## Vérification et dépannage

Le lanceur affiche les diagnostics de `tunnel-client`. Pour demander un diagnostic détaillé :

```powershell
& "$env:LOCALAPPDATA\PowerShell-MCP-Windows\bin\tunnel-client.exe" doctor --profile powershell-recovery --explain
```

Si le tunnel n'est pas visible dans le client MCP :

- vérifiez que le tunnel créé est bien celui configuré dans ce serveur ;
- vérifiez que l'espace de travail ou l'organisation cible dispose de l'accès nécessaire ;
- vérifiez les droits Tunnels Read + Use de la clé runtime ;
- vérifiez que la fenêtre `Start.cmd` est toujours ouverte.

Si la clé DPAPI ne peut plus être déchiffrée, relancez le parcours de configuration selon la procédure de récupération prévue par le mainteneur ; ne tentez pas de modifier le fichier chiffré manuellement.

En cas de problème, consultez [Obtenir de l'aide](../SUPPORT.md). Expurgez les identifiants et les données privées de tout journal partagé.
