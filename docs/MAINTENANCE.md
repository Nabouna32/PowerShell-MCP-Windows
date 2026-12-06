# Maintenance du dépôt

Version : 1.1.1  
Dernière mise à jour : 2026-12-06 10:02:00 (Europe/Paris)

Ce document aide les contributeurs et mainteneurs à comprendre les automatismes du dépôt. Les fichiers YAML restent les sources de vérité des calendriers, permissions et conditions d'exécution.

## Contrôles automatisés

| Contrôle | Définition | Fonction |
|---|---|---|
| CI Windows | [ci.yml](../.github/workflows/ci.yml) | Vérifications PowerShell, tests Windows et MCP, audit npm et revue des dépendances des PR. |
| CodeQL | [codeql.yml](../.github/workflows/codeql.yml) | Analyse JavaScript/TypeScript sur les PR, les changements de `main` et chaque semaine. |
| Dependabot | [dependabot.yml](../.github/dependabot.yml) | Vérification quotidienne des dépendances npm et des actions GitHub. |
| Versions composants | [component-updates.yml](../.github/workflows/component-updates.yml) | Surveillance quotidienne de tunnel-client, des lignes LTS Node.js et des séries PowerShell stable/LTS ; PR sans fusion automatique. |

## Dependabot

La configuration actuelle prévoit :

- deux écosystèmes suivis : npm et GitHub Actions ;
- une vérification quotidienne à 03:00, fuseau `Europe/Paris` ;
- les mises à jour majeures, mineures et correctives ;
- au maximum une PR ouverte par écosystème, soit potentiellement deux PR Dependabot simultanées ;
- aucune fusion automatique.

Le calendrier Dependabot est défini dans [`.github/dependabot.yml`](../.github/dependabot.yml). Le calendrier de surveillance des composants est défini séparément dans [component-updates.yml](../.github/workflows/component-updates.yml). Les deux utilisent le fuseau IANA `Europe/Paris`, sans conversion manuelle en UTC.

## Versions PowerShell

La matrice CI mesure les versions effectivement testées ; elle ne doit jamais devenir une liste blanche d'exécution. Le minimum technique PowerShell 7 est 7.0.0, confirmé par les tests d'intégration Windows et MCP de la CI de la PR #32. Setup accepte toute version PowerShell 7 dont la signature Authenticode est valide et dont l'attribut d'organisation du certificat est exactement `O=Microsoft Corporation`, à partir de ce minimum, y compris les versions intermédiaires et les préversions plus récentes, en signalant celles qui ne figurent pas dans la matrice.

Setup ne télécharge et n'installe aucune version PowerShell. Il sélectionne la version compatible la plus récente déjà installée dans un emplacement protégé, ou utilise Windows PowerShell 5.1 si aucun PowerShell 7 fiable n'est disponible.

Les versions PowerShell suivies sont consignées dans [component-versions.json](../scripts/component-versions.json) : série LTS 7.6 (version observée 7.6.10) et série stable 7.7 (version observée 7.7.0). Le workflow quotidien suit les nouvelles releases de ces deux séries. Une série plus récente non classée est signalée dans le manifeste et proposée en PR ; elle n'est pas automatiquement classée stable ou LTS. Ces versions suivies sont des informations de maintenance, pas des versions téléchargées par Setup.

Ne pas remplacer une installation gérée par MSI, Microsoft Update ou winget.

## Versions Node.js

Le manifeste `scripts/component-versions.json` suit les lignes LTS Node.js actives et leur dernier correctif depuis le calendrier officiel `nodejs/Release` et `nodejs.org/dist/index.json`. Au 2026-12-06, les lignes LTS actives sont 22, 24 et 26.

La CI teste en parallèle les trois lignes LTS actives Node.js 22, 24 et 26. Le résumé quotidien signale tout écart entre les lignes LTS amont et les versions réellement testées. La matrice doit être réévaluée lorsque les statuts LTS évoluent ; les versions testées par la CI ne constituent pas une liste blanche d'exécution.

## Surveillance des composants

Le manifeste canonique [scripts/component-versions.json](../scripts/component-versions.json) épingle la version de tunnel-client et le SHA-256 de chaque archive Windows (AMD64 et ARM64). Setup vérifie cette empreinte avant de copier uniquement l'entrée `tunnel-client.exe` de l'archive dans le runtime protégé.

Le workflow [component-updates.yml](../.github/workflows/component-updates.yml) vise une exécution chaque jour à 03:00, heure de Paris. GitHub Actions peut retarder un déclenchement planifié ; cet horaire n'est pas une garantie temps réel. Il contrôle la dernière release officielle tunnel-client, les versions LTS Node.js et les releases des séries PowerShell stable/LTS. Lorsqu'une version change, il calcule les SHA-256 des nouvelles archives tunnel téléchargées, vérifie leur concordance avec le digest de l'asset GitHub et met à jour le manifeste. Une PR de maintenance est créée ou actualisée ; aucune fusion automatique n'est activée. En l'absence de changement, le résumé indique les versions vérifiées. Toute erreur réseau, API, asset ou empreinte fait échouer le workflow.

La surveillance et les PR ne mettent jamais directement à jour un PC. Le runtime installé vérifie les Releases au démarrage et ne télécharge une nouvelle version qu'après confirmation de l'utilisateur. La décision correspondante est enregistrée dans l'issue [#39](https://github.com/Nabouna32/PowerShell-MCP-Windows/issues/39).

## Publication des Releases

Le workflow [release.yml](../.github/workflows/release.yml) publie une Release lorsqu'un tag `vMAJEUR.MINEUR.CORRECTIF` est poussé. Il refuse le tag si sa version ne correspond pas exactement à celle de `package.json`.

L'archive `PowerShell-MCP-Windows-VERSION.zip` contient les lanceurs, les scripts, le serveur, les manifestes, les dépendances verrouillées, la documentation et les notices de licence nécessaires à Setup. Les dossiers de tests, de développement et les données locales ne sont pas inclus. Après extraction, l'utilisateur lance `Setup.cmd` et choisit le mode portable ou Program Files.

Le fichier `SHA256SUMS.txt` contient l'empreinte SHA-256 de l'archive publiée. Le workflow vérifie également la présence des fichiers requis et l'absence de répertoires interdits avant de créer la Release. Une publication échouée ne doit pas être considérée comme disponible.

Cette empreinte détecte une corruption ou une altération de l'archive par rapport au fichier de sommes publié. Comme l'archive et sa somme proviennent du même dépôt et du même compte GitHub, elle ne constitue pas une preuve indépendante contre la compromission de ce compte ou du dépôt. La publication ne met pas encore à jour les installations existantes : le contrôle et l'application des mises à jour au lancement restent une étape distincte.

## Mise à jour du runtime installé

Le script `scripts/Update-PowerShell-MCP.ps1` est appelé par Start à chaque lancement. Il utilise l'API publique des Releases du dépôt, ne sélectionne que la dernière Release stable et exige un tag semver strict. Une version plus récente est proposée à l'utilisateur ; aucune mise à jour n'est appliquée sans confirmation.

Le helper vérifie la présence et les URL exactes des deux assets attendus, télécharge `SHA256SUMS.txt` et l'archive, compare le SHA-256, contrôle la version interne du paquet et extrait uniquement les chemins attendus. Les entrées ZIP absolues, sortantes, dupliquées, symboliques ou trop volumineuses sont rejetées.

Le paquet applicatif et les dépendances sont préparés dans le dossier temporaire du runtime. L'installation npm utilise `ci --ignore-scripts --no-audit --no-fund`. Le client tunnel est téléchargé séparément depuis le dépôt officiel OpenAI et contrôlé avec l'empreinte épinglée dans `scripts/component-versions.json`. Le remplacement conserve les dossiers de configuration et secrets, les profils, l'état et les données portables. En cas d'échec, les cibles remplacées sont restaurées depuis le staging ; une restauration non confirmée bloque le lancement.

Le helper est copié dans `temp` avant son exécution pour ne pas déplacer son propre fichier pendant la mise à jour. Après succès, Start libère le verrou et se relance depuis les nouveaux scripts.

Les installations antérieures à ce mécanisme ont besoin d'une transition manuelle unique :
- Program Files : lancer le Setup d'une Release officielle plus récente ; après confirmation, il appelle le même updater transactionnel et conserve le tunnel ID et le secret DPAPI sans les déchiffrer ni les réécrire.
- Portable : extraire la Release dans un dossier temporaire, puis copier le contenu de son sous-dossier `PowerShell-MCP-Windows-VERSION` dans le dossier portable existant. Ne pas copier le sous-dossier versionné lui-même et ne pas supprimer `.powershell-mcp-data`.

Le checksum SHA-256 de l'archive MCP est publié avec elle sur le même dépôt GitHub. Il ne protège pas contre une compromission complète de ce dépôt ou du compte propriétaire. La procédure utilisateur et les invites sont décrites dans [INSTALLATION.md](INSTALLATION.md).

## Parcours d'une mise à jour

1. Examiner le changement proposé par Dependabot ou par la surveillance des composants, ainsi que les notes de version officielles.
2. Vérifier les changements majeurs et les éventuelles ruptures de compatibilité.
3. Examiner les résultats de Dependency Review, de npm audit et de CodeQL.
4. Attendre la réussite de la CI et de CodeQL sur le SHA exact de la PR.
5. Fusionner uniquement lorsque les contrôles requis et la revue sont terminés.

Une mise à jour automatique n'est pas une validation automatique du code. Aucune PR de surveillance n'est fusionnée automatiquement.

## Épinglage des actions

Les actions GitHub des workflows sont référencées par SHA de commit complet, accompagné d'un commentaire indiquant leur version lisible. Cela évite qu'une étiquette de version déplacée modifie silencieusement le code exécuté.

Dependabot surveille toujours l'écosystème GitHub Actions et propose les mises à jour de SHA. Chaque changement reste soumis à la revue et aux contrôles CI.

Les étapes checkout utilisent `persist-credentials: false` : le jeton de lecture utilisé pour récupérer le dépôt n'est pas conservé dans la configuration Git locale, accessible ensuite aux scripts exécutés par le workflow.

## Protection de main

La branche `main` est protégée par les règles GitHub du dépôt. Les contrôles requis et la méthode de fusion doivent rester cohérents avec les paramètres de protection configurés sur GitHub. Les fichiers de workflow ne peuvent pas prouver à eux seuls que ces paramètres externes sont activés.

## Maintenance de la documentation

- README : découverte et démarrage rapide.
- `docs/INSTALLATION.md` : installation, configuration et dépannage.
- `docs/ARCHITECTURE.md` : architecture et frontières de sécurité.
- `docs/TESTING.md` : périmètre et limites des contrôles automatisés.
- `CONTRIBUTING.md` : règles de contribution.
- `SECURITY.md` : signalement et précautions de sécurité.

Évitez de recopier les horaires, versions et paramètres d'un workflow dans plusieurs documents. Référencez le fichier de configuration qui fait autorité.
