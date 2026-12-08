# Cabinet : guide d'installation (version 13)

## Contenu du dossier

| Élément | Rôle |
|---|---|
| `site/` | Tout le jeu : à mettre en ligne (index.html, icônes, manifest). Déjà configuré avec votre projet Supabase. |
| `1-supabase-setup.sql` | Comptes et sauvegarde (déjà exécuté chez vous). |
| `2-mot-de-passe-oublie.sql` | Mot de passe oublié par e-mail. |
| `3-classement.sql` | Classement du patrimoine et recherche d'amis. |
| `4-annonces.sql` | Annonces de mise à jour affichées sur l'accueil du jeu. |
| `5-profils.sql` | Photo, entreprise, pays et certifications dans les profils des joueurs. |
| `7-amis-et-biens.sql` | Amis, discussion, et biens (voitures, placements) visibles sur le profil. |
| `6-profils-fiables.sql` | Profils complets pour tous les joueurs, même ceux qui n'ont pas encore mis le jeu à jour. |

## Mise à jour d'un site déjà en ligne (les comptes existants sont conservés)

1. Supabase → SQL Editor : collez et lancez `2-mot-de-passe-oublie.sql`, puis `3-classement.sql` (copier-coller direct, sans retaper).
2. Netlify → votre site → **Deploys** → glissez le dossier `site` sur la zone de dépôt. Le lien reste le même.
3. Les parties déjà créées continuent : rien n'est perdu, les nouveautés s'ajoutent automatiquement.

## Activer l'e-mail « mot de passe oublié » (Brevo, gratuit, 300 e-mails par jour)

1. Créez un compte gratuit sur **brevo.com**.
2. Dans Brevo, ajoutez et **vérifiez** l'adresse expéditrice (par exemple aynsxpp21@gmail.com : Brevo envoie un e-mail de confirmation).
3. Dans Brevo, créez une **clé API** (menu SMTP & API) et copiez-la.
4. Dans Supabase → **Table Editor** → table `app_config` → **Insert row**, deux lignes :
   - `brevo_key` = votre clé API
   - `mail_from` = l'adresse expéditrice vérifiée
5. Test : sur l'écran de connexion, « Mot de passe oublié ? », entrez l'e-mail d'un compte, un code à 6 chiffres arrive (regardez aussi les courriers indésirables).

Si vous voyez « L'envoi d'e-mails n'est pas encore activé », les deux lignes de `app_config` manquent.

## Joueur sans e-mail qui a oublié son mot de passe

Dans Supabase → SQL Editor, lancez (en remplaçant les deux valeurs) :

```
select public.admin_set_password('Nom du joueur', 'nouveauMotDePasse');
```

Puis donnez-lui ce mot de passe provisoire : il pourra le changer dans « Compte et support ».

## Icône

Votre icône est installée (écran d'accueil Android et iPhone, onglet du navigateur). Pour la changer plus tard, envoyez-moi la nouvelle image carrée (1024 x 1024 conseillé).

## Voir vos joueurs

Supabase → Table Editor → `players` : nom, e-mail, patrimoine, dernière sauvegarde. Les mots de passe sont chiffrés.

## Annoncer une mise à jour sur l'accueil (sans renvoyer de fichier)

1. Une seule fois : lancez `4-annonces.sql` dans Supabase (SQL Editor, New query, coller, Run).
2. Pour annoncer quelque chose : Supabase → **Table Editor** → table `announcements` → **Insert row**, remplissez `title` (titre) et `body` (texte), puis enregistrez.
3. Les joueurs voient l'annonce sur l'accueil avec un bouton « Compris » (en quelques minutes, ou à la prochaine ouverture du jeu). Pour la retirer, décochez `active`.

Les changements du jeu lui-même (nouvelles fonctions) demandent toujours de glisser le dossier `site` sur Netlify. Chaque nouvelle version que je vous donne contiendra aussi sa propre fenêtre « ce qui change » sur l'accueil.
