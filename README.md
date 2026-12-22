# Mytikas

For bug reports, checkout setup and local testing, see [Contributing](CONTRIBUTING.md).

Mytikas brings the guild's recruitment tools and Kill on Sight board into one World of Warcraft addon. Open its window from the minimap to post a recruitment message, review enemy sightings and bounties, or see the installed version.

## Review a guild website upload

When the guild enables reviewed website submissions, an administrator uploads an installable ZIP, its version, and public release notes through the official release form. The synchronizer opens a pull request from `Laymer/Mytikas` to this repository. Review the complete diff under `Mytikas/`, including deleted files, read the player-facing notes in the PR, and check the Addon behavior result before merging. Close the PR to decline the submission.

After merge, the synchronizer compares the merged addon files with the stored ZIP, waits for the addon checks, and tags the reviewed commit. It attaches the original ZIP to a draft release and verifies the asset digest before publishing. The published event runs the CurseForge workflow below. Members can download the release on the website once it is published on GitHub. A CurseForge receipt records submission to CurseForge, whose moderation status is visible in the author dashboard.

If a maintainer changes the addon contents during review, submit the revised ZIP under a new version for review. The release must match the reviewed source and the administrator’s original ZIP. For a failed CurseForge submission after GitHub publication, follow **Recover a release** below.

## Publish a release manually

Once the CurseForge project is connected, publishing a stable GitHub release starts the upload. GitHub Actions builds the installable ZIP, attaches it to the release, and submits the same bytes to CurseForge. Member Home can continue importing the GitHub asset.

1. Update `## Version` in `Mytikas/Mytikas.toc` and add the changes to `Mytikas/CHANGELOG.txt`. If moving to a new Forever client version, update both the TOC and the supported Forever version in `scripts/publish_curseforge.py`. Merge the changes to `main` after **Addon behavior** passes.
2. In GitHub Releases, select **Draft a new release**. Choose a new tag matching the manifest with a leading `v` (for example, `v1.0.2` for `1.0.2`), and target the reviewed commit on `main`. Copy the reviewed version entry from the packaged changelog into the release body. Build the entry from the player-facing answers in merged PRs and reconcile it against the previous-tag comparison. This text becomes the public CurseForge changelog. Leave the prerelease box unchecked. [Draft a GitHub release](https://github.com/Mytikas-Monster/OlympusMytikas/releases/new)
3. Click **Publish release**. Open **Actions → Publish to CurseForge** for the result. The release assets should include `Mytikas-X.Y.Z.zip` and, once CurseForge accepts the upload, `curseforge-receipt.json` containing its file ID. [Workflow runs](https://github.com/Mytikas-Monster/OlympusMytikas/actions/workflows/publish-curseforge.yml)
4. Open the file in the CurseForge author dashboard to see its moderation status. Once approved, check that the public Files page offers the tagged version for **WoW Forever**. A player can install it from the CurseForge app for their Forever installation. For a direct check, download the public file and compare its SHA-256 with the GitHub release asset digest. [CurseForge file submission and review](https://support.curseforge.com/support/solutions/articles/9000197241-creating-and-submitting-a-project)

### Verify the release players receive

Run `git ls-remote origin refs/tags/vX.Y.Z` before publication to confirm the tag is available. After publication, compare the remote tag SHA with the commit tested in the release-preparation PR. Keep the workflow run URL, receipt file ID and SHA-256 together.

Check the author dashboard until the file clears Processing and Under Review. Open the project’s public Files page and confirm the version, Release type and Forever game version. Download that file and the GitHub asset into separate directories, then run `sha256sum` on both. A CDN download can succeed while moderation is pending.

Back up the existing addon folder. Select **Forever** in the desktop app’s World of Warcraft dropdown. Use **Update** under **My Addons** if offered, or use **Browse** to find the project and install it. Check the installed version in the client and the TOC, compare the installed files to the ZIP, and keep existing character settings in `WTF`. Record the desktop result separately from the CDN check.

For 1.0.2 the tested commit was `1f2539d`, the CurseForge file ID was `9753095`, and both download digests were `67fc6b1632dea15d6cda76a65154ac3df5216fc12d89b827fb738b4f6d348564`. [Publisher run](https://github.com/Mytikas-Monster/OlympusMytikas/actions/runs/45039085783) · [GitHub release](https://github.com/Mytikas-Monster/OlympusMytikas/releases/tag/v1.0.2) · [CurseForge file](https://www.curseforge.com/wow/addons/olympus-mytikas/files/9753095)

## Connect CurseForge for the first time

1. Sign in to the CurseForge author account that manages **Mytikas**. Open its project, or create a **World of Warcraft → Addons** project with **Guild** as its primary category. Use the guild's logo and owner-approved license and distribution settings. Copy the numeric project ID from the project overview. [Author dashboard](https://authors.curseforge.com/) · [Create a project](https://authors.curseforge.com/#/projects/create/choose-game)
2. Generate an author upload token for an account with file-upload permission on the project. In the GitHub repository, go to **Settings → Secrets and variables → Actions**. Under **Variables**, create `CURSEFORGE_PROJECT_ID` with the numeric project ID. Under **Secrets**, create `CURSEFORGE_API_TOKEN` with the token. The workflow uses GitHub's automatic token to attach the ZIP and record the upload. Keep release assets writable for those steps. [CurseForge Upload API and token settings](https://support.curseforge.com/support/solutions/articles/9000197321) · [GitHub Actions settings](https://github.com/Mytikas-Monster/OlympusMytikas/settings/secrets/actions)
3. For the first file on a new listing, open **Actions → Publish to CurseForge → Run workflow**. Select `main` and enter the existing release tag `v1.0.1`. This submits the original GitHub ZIP with SHA-256 `bfdcf506002e4d63da4b2bffb7d8b9603e07a7f8ab95d33dd83b9b7f7b23893b`. Check the dashboard for a single **Release** file for **WoW Forever 1.60.1**, set for automatic release after moderation. [Release v1.0.1](https://github.com/Mytikas-Monster/OlympusMytikas/releases/tag/v1.0.1)

**Suggested listing copy**

| Field | Text |
| --- | --- |
| Name | Mytikas |
| Summary | Guild recruitment messages, enemy sightings, bounties and map pins for Mytikas in WoW Forever. |
| Description | Click the minimap button to open the guild window. The Recruit tab lets you choose or write a recruitment ad and post it to General and Trade. The Kill on Sight tab shares reports of enemy players and their last-known locations with guildmates, tracks bounties, and shows the monthly hunter board. The addon includes its map libraries. |

## Recover a release

To retry submission of an existing release ZIP, use **Run workflow** on `main` and enter the original tag. If a new GitHub release failed before its ZIP was attached, open its original release-triggered run and choose **Re-run failed jobs** to retry packaging. A matching receipt makes subsequent runs safe. Keep the same ZIP for each version. Ship changed addon bytes under a new version and tag.

| Result | Maintainer action |
| --- | --- |
| Setup or compatibility check failed before submission | Read the failed step, fix the named setting or version mapping, then run the workflow for the same tag. |
| CurseForge returned a file ID | Check that file's status in the author dashboard. If moderation requests changes, follow the feedback there. |
| Only `curseforge-pending.json` exists | Wait for any active run for the tag to finish. Check **Files** in the author dashboard, including files under review. A network timeout can occur after CurseForge received the file. |

If the dashboard contains the file after an interrupted upload, verify its filename, project and SHA-256 against the GitHub archive. Record the confirmed file ID to complete the receipt without another upload. Run the commands below with GitHub CLI and `jq`, substituting the affected tag and actual numeric file ID.

```sh
repo=Mytikas-Monster/Mytikas
tag=v1.0.2
file_id=1234567
receipt_dir=$(mktemp -d)
gh release download "$tag" -R "$repo" -p curseforge-pending.json -D "$receipt_dir"
jq --argjson id "$file_id" '. + {fileId: $id}' \
  "$receipt_dir/curseforge-pending.json" > "$receipt_dir/curseforge-receipt.json"
gh release upload "$tag" "$receipt_dir/curseforge-receipt.json" -R "$repo"
```

If the author confirms that no upload occurred, clear the pending marker for that tag with `gh release delete-asset "$tag" curseforge-pending.json -R "$repo" --yes`. Dispatch the workflow again. Keep the marker while the outcome is uncertain.

## Local checks

For the full PR checks, follow [the tool setup](CONTRIBUTING.md#check-a-change) and run `./scripts/qa.sh origin/main HEAD` from a clean organization clone. To test packaging without publishing, use a local release tag whose manifest has the matching version. The package commands use the tree stored in that tag.

```sh
./scripts/check.sh
tag=v1.0.2
archive_dir=$(mktemp -d)
archive="$archive_dir/Mytikas-${tag#v}.zip"
python3 scripts/package_addon.py build "$tag" "$archive"
python3 scripts/package_addon.py validate "$tag" "$archive"
```
