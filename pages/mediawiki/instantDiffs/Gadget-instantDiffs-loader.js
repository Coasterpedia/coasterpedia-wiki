window.instantDiffs = window.instantDiffs || {};
instantDiffs.settings = instantDiffs.settings || {};
instantDiffs.settings.enableMobile = false;

/* We can't load the gadget script directly because of ResourceLoader can't parse the JS syntax properly */
mw.loader.load( 'https://coasterpedia.net/w/index.php?title=MediaWiki:Gadget-instantDiffs.js&action=raw&ctype=text/javascript' );
