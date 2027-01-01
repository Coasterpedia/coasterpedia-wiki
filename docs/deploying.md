# Deploying to the wiki

When a pull request is merged, GitHub runs every check again and then copies the changed pages to the wiki. You don't need to do anything else. The **Deploy** run on the [Actions page](https://github.com/Coasterpedia/coasterpedia-wiki/actions) lists what it copied, and each page's history on the wiki links back to the commit.

Until the wiki account below is set up, the run only says what it would copy.

To see the same list yourself, run this. It doesn't change anything:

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
| Somebody edited the page on the wiki, and the repo has a new version too | Stops, and copies nothing at all |
| The page was deleted or moved on the wiki | Stops, and copies nothing at all |

When it stops, the run names each page and the revision it found. For each one:

1. Compare the live page with the file here.
2. If the wiki's edit is worth keeping, add it to the file in a pull request and merge that.
3. On the Actions page, open **Deploy** and choose **Run workflow**. Paste the page and revision from the failed run, such as `Module:Example@12345`.

If someone edits the page again after you looked, the revision no longer matches and it stops again.

## Undoing a deploy

Revert the pull request on GitHub and merge the revert. The deploy puts the earlier version back.

In a hurry, you can undo the edit on the wiki instead. Later deploys leave that page alone, so it stays undone until you change the file here.

## Good to know

- Styles and modules go first, in the order they need each other, and then templates, gadgets and documentation. The whole copy takes a few seconds for each page.
- If the wiki refuses a page partway through, the run says which pages were copied and which weren't. Fix the problem and run it again, and it carries on with the rest.
- Deleting a file here doesn't delete the page. Delete that on the wiki.
- The wiki changes some text as it saves. Four tildes become a signature, for example. `tools/paths.py --check` looks for this in scripts, styles, modules and JSON, and the deploy asks the wiki about every page before it copies any.

## Setting up the wiki account

The deploy needs its own account on the wiki, and the account needs these rights: `edit`, `createpage`, `editinterface`, `editsitecss`, `editsitejs`, `editsitejson`, `editprotected`, `runcargoqueries` and `skipcaptcha`. No existing group has exactly these, so it needs a group of its own.

1. Create the account, turn on two-factor authentication and add it to that group.
2. Signed in as that account, open `Special:OAuthConsumerRegistration/propose/oauth2`. Choose "This consumer is for use only by" that account, and allow it to edit pages, create pages, edit protected pages, edit sitewide CSS and JavaScript, and use Cargo.
3. Copy the access token. The wiki only shows it once.
4. In this repo's settings, open **Environments**, then **wiki**. Limit it to the `main` branch, then add the token as a secret called `WIKI_TOKEN`.

Anyone with the token can change the site's scripts, so don't put it anywhere else. To cancel it, disable the consumer on the wiki.
