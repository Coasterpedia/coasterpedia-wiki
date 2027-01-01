# Coasterpedia wiki code

The Lua modules, templates, gadgets and site styles behind [Coasterpedia](https://coasterpedia.net), a wiki about amusement rides.

| Folder | What's in it |
| --- | --- |
| [`pages/`](pages) | Every wiki page this repo looks after. A file's path gives its title, so `pages/module/Mbox/Mbox.lua` is [Module:Mbox](https://coasterpedia.net/wiki/Module:Mbox). `README.mediawiki` beside it is its documentation page. |
| [`tests/`](tests) | Tests for the modules, gadgets and deploy script. They run without the wiki. |
| [`tools/`](tools) | The scripts that run the tests, copy pages to the wiki, and work out which file is which page. |
| [`docs/deploying.md`](docs/deploying.md) | How merged changes get to the wiki, and what to do if somebody has edited a page there. |
| [`docs/design-standards.md`](docs/design-standards.md) | How things should look, move and read. |

## Running the tests

There are two sets.

`testcases.lua` beside a module holds its tests, and new module tests go there. They run on Lua 5.1, which is what the wiki uses, in the [Star Citizen Wiki's runner](https://github.com/StarCitizenTools/mediawiki-scribuntounit). You need Python 3 and `lua5.1`:

```sh
python3 tools/test_lua.py
```

`tests/` holds the gadget tests and the older module tests. You need Python 3, Lua 5.4 and Node, and the gadget tests need Vue:

```sh
npm ci --prefix tests/gadget/ImageWizard
python3 tools/test.py
```

GitHub runs both sets on every pull request, along with some quicker checks: `tools/paths.py --check`, `tools/lint_lua.py` and the deploy script's own tests. `main` only takes changes that pass all of them.

Add a word to either to run only some of them, such as `python3 tools/test_lua.py Scope`.
