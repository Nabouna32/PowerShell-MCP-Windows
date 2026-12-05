# Contribuer

Version : 1.0.0  
Dernière mise à jour : 2026-12-05 14:20:19 (Europe/Paris)

Les contributions sont ouvertes. Toute proposition passe par une demande de fusion (Pull Request) et reste soumise à la revue et à la validation du mainteneur.

## Avant de commencer

1. Consultez le [README](README.md), les règles du dépôt dans [AGENTS.md](AGENTS.md) et la [politique de sécurité](SECURITY.md).
2. Pour un changement important, ouvrez d'abord une issue afin de discuter du besoin et de l'approche.
3. Vérifiez qu'aucune demande de fusion équivalente n'est déjà ouverte.

## Environnement

- Windows 10 ou 11.
- Node.js 22 ou supérieur.
- PowerShell 5.1 ou supérieur.
- Dépendances verrouillées par `package-lock.json`.

Installation des dépendances :

```powershell
npm ci
```

Vérifications disponibles :

```powershell
npm run check
npm test
```

Les tests couvrent notamment l'exécution PowerShell locale, le protocole MCP stdio, la saisie masquée, DPAPI, la validation de configuration et les scénarios simulés du client de tunnel. Ils ne valident pas l'autorisation d'une vraie clé runtime OpenAI ni l'association réelle d'un tunnel à un espace de travail ChatGPT.

## Soumettre une demande de fusion

- Créez une branche dédiée à votre changement.
- Gardez les changements ciblés et expliquez le besoin, la solution et les compromis.
- Ajoutez ou adaptez les tests lorsque le comportement change.
- Mettez à jour la documentation concernée dans la même demande.
- Décrivez les risques de sécurité et les effets sur les privilèges Windows.
- Ouvrez une PR vers `main` en utilisant le modèle fourni.

La CI Windows doit réussir sur le commit exact de la PR. Le mainteneur effectue la revue et décide de l'intégration. Une PR ouverte ne signifie pas qu'un changement est accepté.

## Règles de contribution

- Communication et documentation en français ; identifiants de code en anglais.
- Ne commitez aucun secret, jeton, certificat privé, profil local, fichier DPAPI ou donnée personnelle.
- Ne demandez jamais à un contributeur de publier une clé runtime.
- Préservez le transport MCP stdio : les journaux du serveur restent sur stderr.
- Ne transformez pas le serveur en endpoint public non authentifié.
- Ne masquez pas les erreurs par des mécanismes de secours silencieux.
- Toute modification qui élargit l'accès, change le modèle de privilèges ou collecte des données doit être explicitement justifiée.

Le mainteneur peut demander des modifications, refuser une PR ou fermer une contribution qui ne respecte pas ces règles.
