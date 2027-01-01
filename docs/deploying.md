# Deploying to the wiki

When a pull request is merged, GitHub runs every check again and then copies the changed pages to the wiki. You don't need to do anything else. The **Deploy** run on the [Actions page](https://github.com/Coasterpedia/coasterpedia-wiki/actions) lists what it copied, and each page's history on the wiki links back to the commit. The edits are marked as bot edits, so recent changes hides them unless you choose to show bots.

To see what the wiki is missing at any time, run this. It doesn't change anything:

```sh
python3 tools/deploy.py
```

## If somebody edited the page on the wiki

Before copying anything, the deploy compares every page here with the live one.

| What it finds | What it does |
| --- | --- |
| The wiki has an older version from this repo | Updates the page |
| The page doesn't exist yet | Creates it |
| Somebody edited the page on the wiki, and the repo has nothing new for it | Leaves it alone and names it in the run |
| Somebody edited the page on the wiki, and the repo has a new version too | Doesn't copy it, and the run fails |
| The page was deleted or moved on the wiki | Doesn't copy it, and the run fails |

If one of those last two happens to a module, a template or a `MediaWiki:` page, nothing else is copied either, because code depends on other code. If it's a text page, such as a help page, the rest is still copied.

The run names each page and the revision it found. For each one:

1. Compare the live page with the file here.
2. If the wiki's edit is worth keeping, add it to the file in a pull request and merge that.
3. On the Actions page, open **Deploy** and choose **Run workflow**. Paste the page and revision from the failed run, such as `Module:Example@12345`.

If someone edits the page again after you looked, the revision no longer matches and it won't be copied.

Anyone can edit the help pages, guides and policies on the wiki. Before you change one here, run `python3 tools/deploy.py`. If it says the page was edited, bring that edit into your pull request first.

## Edits made on the wiki

Every night at about 3:30am UK time in winter, and 4:30am in summer, GitHub looks for pages here that somebody has edited on the wiki. If it finds any, it opens a pull request called "Bring in edits made on the wiki". To look straight away, open **Wiki edits** on the Actions page and choose **Run workflow**.

- **To keep the edits**, merge it. The wiki already has them, so nothing there changes.
- **To refuse one**, don't merge it. Put the repo's version back with the **Deploy** workflow, as in step 3 above. The pull request has the text to paste, and the next night it drops that page.
- **To keep part of an edit**, change the text in the pull request and merge that. The deploy then reports a conflict, because the wiki still has the rest of the edit. Settle it as above.

Once you've added a commit of your own to the pull request, the nightly run leaves it alone.

If a page was changed on the wiki and here too, it isn't put in the pull request. The run fails, and GitHub emails whoever last changed its schedule.

GitHub turns off nightly runs in a public repo after 60 days without a commit. It sends an email first, and the Actions page has a button to turn them back on.

## Undoing a deploy

Revert the pull request on GitHub and merge the revert. The deploy puts the earlier version back.

In a hurry, you can undo the edit on the wiki instead. Later deploys leave that page alone, so it stays undone until you change the file here.

## Good to know

- Styles and modules go first, in the order they need each other, and then templates, gadgets and documentation. The whole copy takes a few seconds for each page.
- If the wiki refuses a page partway through, the run says which pages were copied and which weren't. Fix the problem and run it again, and it carries on with the rest.
- Deleting a file here doesn't delete the page. Delete that on the wiki.
- The wiki changes some text as it saves. Four tildes become a signature, for example. `tools/paths.py --check` looks for this in scripts, styles, modules and JSON, and the deploy asks the wiki about every page before it copies any. It also checks that DeployBot is allowed to save each one.

## Setting up the wiki account

The deploy signs in as [DeployBot](https://coasterpedia.net/wiki/User:DeployBot).

1. Confirm the account's email address. The wiki doesn't give out a token without one.
2. Turn on two-factor authentication.
3. Add the account to the **deploy** group, which can save scripts, styles and protected pages. Keep it in the **bot** group too. A new account isn't autoconfirmed, so without that group the wiki limits it to 8 edits a minute and asks for a captcha when it creates a page.
4. Signed in as DeployBot, open `Special:OAuthConsumerRegistration/propose/oauth2`. Choose the option that limits it to your own account, and allow it to:
   - High-volume (bot) access
   - Edit existing pages
   - Create, edit, and move pages
   - Edit protected pages
   - Protect and unprotect pages, which the wiki also asks for when a page is locked because a protected page uses it. The main page does this to everything on it
   - Edit sitewide and user CSS/JS
   - Create, query and delete data through the Cargo extension, which is what lets it save modules
5. Copy the access token. The wiki only shows it once. What it allows can't be changed later, so to add something you have to make a new one.
6. In this repo's settings, open **Environments**, then **wiki**. Limit it to the `main` branch, then add the token as a secret called `WIKI_TOKEN`.

Anyone with the token can change the site's scripts, so don't put it anywhere else. To cancel it, disable the consumer on the wiki.
