# Releasing an AddOn

A pushed tag `<AddOnFolder>-v<version>` releases that AddOn: the [Release workflow](../.github/workflows/release.yml) runs the tests, builds the zip with [`scripts/release_addon.py`](../scripts/release_addon.py), makes a GitHub release and uploads the zip to CurseForge as a file for game version 3.3.5. Backports (`backports/`) are not released this way: they belong to their authors.

## Once

1. Generate an API token in the CurseForge authors console: https://authors.curseforge.com/#/settings/api-tokens
2. Save it as a secret of this repository and paste it when asked:

   ```bash
   gh secret set CURSEFORGE_API_TOKEN --repo matejkadlec/wotlk-addons
   ```

The token can upload to every project of the account. It belongs only into that secret, never into a file or a chat.

## A new project

1. Create the project in the authors console: game World of Warcraft, the name of the `.toc` without color codes, license All Rights Reserved, the AddOn's `README.md` as the description
2. Put its Project ID into the `.toc`: `## X-Curse-Project-ID: 123456`
3. Release its first version as below. CurseForge reviews a new project once it has a file

## Every version

1. `## Version:` in the `.toc` and a section `## <version>` in the AddOn's `CHANGELOG.md`, written for players. The change that needs the release has both already
2. Merge into `master`
3. Optional dry run: Actions -> Release -> Run workflow with the tag. It runs every check, the project ID and the token included, and keeps the zip as an artifact of the run
4. Tag and push:

   ```bash
   git switch master && git pull --ff-only
   git tag WOTLKChatCopy-v1.2
   git push origin WOTLKChatCopy-v1.2
   ```

A tag ending in `-beta` or `-alpha` uploads the file with that type.

## When it fails

Before the GitHub release and the upload, the run checks the tag, the changelog section, the project ID, the token and the game version, and says what is wrong. Fix it, delete the tag (`git push --delete origin <tag>`) and tag again.

If the upload itself got no clear answer, look at the project's Files tab first: the file may be there although the run is red.
