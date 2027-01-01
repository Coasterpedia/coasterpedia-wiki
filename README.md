# Coasterpedia wiki code

The Lua modules, templates, gadgets and site styles behind [Coasterpedia](https://coasterpedia.net), a wiki about amusement rides.

| Folder | What's in it |
| --- | --- |
| [`pages/`](pages) | Every wiki page this repo looks after. A file's path gives its title, so `pages/module/Mbox/Mbox.lua` is [Module:Mbox](https://coasterpedia.net/wiki/Module:Mbox). `README.mediawiki` beside it is its documentation page. |
| [`tests/`](tests) | Tests for the modules and gadgets. They run without the wiki. |
| [`tools/`](tools) | The scripts that run the tests and work out which file is which page. |
| [`docs/design-standards.md`](docs/design-standards.md) | How things should look, move and read. |

## Running the tests

You need Python 3, Lua 5.4 and Node. The gadget tests also need Vue:

```sh
npm ci --prefix tests/gadget/ImageWizard
python3 tools/test.py
```

Add a word to run only some of them, such as `python3 tools/test.py Rankings`.
