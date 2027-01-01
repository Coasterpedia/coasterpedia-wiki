/**
 * image-wizard-api.js — transport layer for the image-upload wizard gadget.
 *
 *   READS  go through Module:ImageSubjects via action=parse, as
 *          attraction-browser-api.js reads Module:AttractionBrowser. The Lua
 *          wraps its JSON in <div class="imagesubjects-data">, extracted here.
 *   WRITES go direct via mw.Api as the logged-in user — no OAuth, no bounce.
 *   BYTES  for URL-sourced photos come from the same-origin, cookie-gated
 *          /imagefetch service, never from the wiki.
 *
 * Write and fetch paths carry TODO(backend) seams where a contract is still
 * pending: the /imagefetch envelope, the Images edge-template param names, and
 * the NN title-sequence format. Reads have no such seams.
 */

const api = new mw.Api();

// The source catalogue owns the provenance vocabulary, including which change tag
// each source maps to; see uploadTags below.
const { sourceTagFor, sourceIdFromLabel } = require( './image-wizard-source.js' );

/* ============================================================================
 * Concurrency pool — bounded-parallel batch runner
 *
 * The batch stages are latency-bound network loops, so running them one at a
 * time leaves the connection idle between round-trips. The equivalent of
 * UploadWizard's uw.ConcurrentQueue (maxSimultaneousConnections, default 3).
 *
 * Invokes `worker` over `items` with at most `limit` active, starting the next
 * the instant one settles. Optional `shouldStop()` is polled before each launch,
 * so a Cancel stops scheduling while running tasks settle. Resolves to a results
 * array in ITEM order; a worker that rejects is captured as `{ __error }` rather
 * than aborting the pool, which callers handling their own errors can ignore.
 * ==========================================================================*/

const CONCURRENCY = 3;

// /imagefetch runs wider than everything else. Flickr streams an original it
// hasn't cached at ~2 Mbit/s per file however it's asked (ranged requests just
// queue behind each other), so the only way to go faster is more files at once.
// Each in-flight fetch buffers up to 32 MB on the services box. Stashes stay
// capped at CONCURRENCY by stashGate whatever pool calls stashFile.
const FETCH_CONCURRENCY = 6;

// A shared cap on how many calls of one kind are in flight, across every pool.
function makeGate( limit ) {
	let active = 0;
	const waiting = [];
	function release() {
		active--;
		if ( waiting.length ) { active++; waiting.shift()(); }
	}
	return function ( task ) {
		return new Promise( function ( resolve ) {
			if ( active < limit ) { active++; resolve(); } else { waiting.push( resolve ); }
		} ).then( task ).then(
			function ( v ) { release(); return v; },
			function ( e ) { release(); throw e; }
		);
	};
}

const stashGate = makeGate( CONCURRENCY );

// Publishing must NOT run in parallel. Cargo 3.9.3 does its entire write inline
// in PageSaveComplete, and its insert takes an exclusive lock on Images via
// `SELECT _ID ... FOR UPDATE` in a different order than the DELETEs the same
// hook just issued. Two concurrent publishes deadlock on that pair; InnoDB kills
// one and the error unwinds before _pageData/_fileData are written — leaving a
// file whose bytes and revision committed fine but which has no Cargo row.
//
// Serialising costs little (the bytes are already stashed, so publish is a short
// request). It cannot help when two DIFFERENT users publish at once;
// awaitCargoRows repairs that case after the fact.
const PUBLISH_CONCURRENCY = 1;

// Ceiling on photos in the wizard at once, across every entry point. Not a
// rendering limit but a throughput one: each photo is a fetch plus a stash with
// every byte proxied, and the run must finish in one sitting because stashed
// filekeys expire ($wgUploadStashMaxAge).
const MAX_QUEUE = 100;

function runPool( items, limit, worker, shouldStop ) {
	limit = Math.max( 1, limit || CONCURRENCY );
	return new Promise( function ( resolve ) {
		const results = new Array( items.length );
		let next = 0, active = 0, settled = false;

		function finish() {
			if ( settled ) { return; }
			const stopped = shouldStop ? shouldStop() : false;
			if ( active === 0 && ( next >= items.length || stopped ) ) {
				settled = true;
				resolve( results );
			}
		}

		function pump() {
			while ( active < limit && next < items.length && !( shouldStop && shouldStop() ) ) {
				const i = next++;
				active++;
				Promise.resolve()
					.then( function () { return worker( items[ i ], i ); } )
					.then(
						function ( r ) { results[ i ] = r; },
						function ( err ) { results[ i ] = { __error: err }; }
					)
					.then( function () {
						active--;
						pump();
						finish();
					} );
			}
			finish();
		}

		pump();
	} );
}

/* ============================================================================
 * API error classification + transient-failure retry
 *
 * mw.Api rejects in jQuery style — ( code, result ). apiCall() normalises that
 * into a native promise rejecting with an Error carrying `.code` and `.result`,
 * so the logic below reads one shape. withApiRetry() then handles the two
 * transient failures a long stash→tag→publish session actually hits:
 *
 *   • ratelimited — the per-user upload throttle. Retrying immediately re-arms
 *       it, so the ENTIRE batch backs off behind a shared gate with exponential
 *       delay rather than each worker hammering independently.
 *   • badtoken — a CSRF token gone stale. Invalidate and retry once.
 *       (postWithEditToken does this already; api.upload does not.)
 *
 * Stash-lost codes mean a filekey expired or was dropped between stash and
 * publish. The bytes are gone from the data model by Finish, so these cannot be
 * silently re-stashed and surface as an actionable "session expired" message.
 * ==========================================================================*/

const STASH_LOST_CODES = [
	'stashfailed', 'stashnosuchfile', 'stashedfilenotfound', 'stasherror',
	'bad_filekey', 'badfilekey', 'invalid-file-key', 'nosuchfilekey',
	'stash-not-found', 'filenotfound'
];
function isStashLost( code ) { return STASH_LOST_CODES.indexOf( String( code ) ) !== -1; }

// Content/verification failures: the bytes themselves are unusable (wrong MIME,
// banned type, illegal/oversized name, empty). Retrying identical bytes can never
// help — a Flickr album can hand back a .jpg that is really a video, exactly this.
// These surface as a PERMANENT rejection (no retry), distinct from transient errors.
const PERMANENT_UPLOAD_CODES = [
	'verification-error', 'filetype-mime-mismatch', 'filetype-badmime',
	'filetype-banned', 'filetype-banned-type', 'filetype-missing',
	'filetype-unwanted-type', 'illegal-filename', 'windows-nonascii-filename',
	'filename-toolong', 'emptyfile', 'empty-file', 'file-too-large'
];
function isPermanentUpload( code ) { return PERMANENT_UPLOAD_CODES.indexOf( String( code ) ) !== -1; }

// Auth failures — a THIRD category, neither transient nor permanent. The bytes
// are fine and the work is recoverable, but not by retrying now: the session is
// gone, or the account never had the right. Retryable would offer a button that
// can never succeed; permanent would discard good photos. So they get their own
// state and a message saying what to actually do.
//
// `assert: 'user'` on every write makes this fire deterministically as
// assertuserfailed, rather than guessing which permission code an action emits.
//
// Excludes 'blocked'/'autoblocked': signing in again does not clear a block, so
// those fall through to the generic path, where MediaWiki's own `info` carries
// the block reason and expiry.
const AUTH_LOST_CODES = [
	'assertuserfailed', 'assertnameduserfailed',
	'mustbeloggedin', 'notloggedin', 'login-required',
	'permissiondenied', 'cantupload', 'cantupload-permission',
	'readapidenied', 'writeapidenied'
];
function isAuthLost( code ) { return AUTH_LOST_CODES.indexOf( String( code ) ) !== -1; }

/* ============================================================================
 * Entry gate — may this user upload at all?
 *
 * Asked ONCE at mount, before anything droppable renders, so a refusal costs the
 * user nothing — no file picked, no bytes stashed. A wall met AFTER investing
 * effort is the expensive kind of no.
 *
 * The gadget itself only loads for accounts holding `upload` (rights=upload on
 * its definition line), so in practice this is the BLOCK check: gadget load
 * conditions test rights and ignore blocks, and an ordinary block doesn't remove
 * a right. The rights test stays as a cheap backstop for a page left open across
 * a sign-out.
 *
 * FAILS OPEN — a network blip must not lock out a legitimate uploader, and the
 * write path is independently guarded by `assert: 'user'` (see AUTH_LOST_CODES).
 * The change-tag list it also carries fails CLOSED on the same blip, deliberately
 * opposite: guessing a tag name wrong rejects the whole upload.
 *
 * @returns {Promise<Object>} { ok, loggedIn, name, missing, block }
 */
const REQUIRED_RIGHTS = [ 'edit', 'upload' ];

function checkUploadAccess() {
	return api.get( {
		action:        'query',
		meta:          'userinfo',
		// Piggybacked, not a second request: list=tags is the same action=query, so
		// learning which change tags this wiki will accept costs no extra round-trip
		// and is settled long before any publish can run (see uploadTags).
		list:          'tags',
		uiprop:        'rights|blockinfo',
		tgprop:        'source',
		tglimit:       'max',
		formatversion: 2
	} ).then( function ( res ) {
		const ui     = ( res && res.query && res.query.userinfo ) || {};
		const rights = ui.rights || [];
		const missing = REQUIRED_RIGHTS.filter( function ( r ) {
			return rights.indexOf( r ) === -1;
		} );
		// `applychangetags` is NOT in REQUIRED_RIGHTS: tags are a patrolling
		// convenience, and a user who can upload but somehow can't tag should still
		// upload. So the right gates the tags, not the wizard.
		if ( rights.indexOf( 'applychangetags' ) !== -1 ) {
			allowedTags = new Set(
				( ( res.query && res.query.tags ) || [] )
					// Exactly the set the upload API's `tags` enum accepts: tags
					// Special:Tags defines explicitly. A software/extension-defined
					// tag is not client-applicable, and offering one fails the upload.
					.filter( function ( t ) { return ( t.source || [] ).indexOf( 'manual' ) !== -1; } )
					.map( function ( t ) { return t.name; } )
			);
		}
		// Sitewide blocks only. A partial block (one page, a namespace, or an action
		// such as upload itself) still sets blockid, but userinfo doesn't say WHAT
		// it restricts — so refusing here would turn away someone barred from a
		// single talk page. Let them in; if the block does cover this upload, the
		// upload API refuses it with the block's own message.
		const block = ( ui.blockid && !ui.blockpartial ) ? {
			reason: ui.blockreason || '',
			expiry: ui.blockexpiry || ''
		} : null;
		return {
			ok:       missing.length === 0 && !block,
			loggedIn: !ui.anon,
			name:     ui.name || '',
			missing:  missing,
			block:    block,
			// The full list, so a caller can ask about a right this gate does not
			// require: the file-page editor offers a rename only to someone
			// holding `movefile`, and hiding that field beats a save that fails
			// half-way through.
			rights:   rights
		};
	} ).catch( function () {
		return { ok: true, loggedIn: true, name: '', missing: [], block: null, rights: [], unknown: true };
	} );
}

// Pull MediaWiki's own human message off a rejected result, across the error
// shapes mw.Api can return (classic error.info, or errorformat errors[0]).
function apiInfo( result ) {
	const e = result && ( result.error || ( result.errors && result.errors[ 0 ] ) );
	return e && ( e.info || e[ '*' ] || e.html || e.text );
}

// Human message for a rejected API Error (see apiCall). We DON'T hand-write a
// string per error code — MediaWiki's own `info` already says exactly why (wrong
// MIME type, banned extension, illegal name, …), is always specific, and needs no
// maintenance as new failure modes appear. We only override for stash-loss, where
// there's no useful server text and the actionable step ("re-add") isn't obvious.
function errText( err ) {
	if ( !err ) { return 'unknown error'; }
	if ( isStashLost( err.code ) ) {
		return 'The upload session expired. Remove this photo and add it again.';
	}
	// Server text here is a bare "You must be logged in", which doesn't tell the
	// user the one thing that matters: their queue survived, and a new tab fixes
	// it. Navigating this tab to the login form would destroy the queue outright.
	if ( isAuthLost( err.code ) ) {
		return 'You’ve been signed out. Sign in again in another tab, then retry. Your photos are still here.';
	}
	return String( apiInfo( err.result ) || err.message || err.code || 'upload failed' );
}

// Normalise a mw.Api call (jQuery promise rejecting with ( code, result )) into a
// native promise rejecting with an Error carrying `.code` / `.result`.
function apiCall( factory ) {
	return new Promise( function ( resolve, reject ) {
		factory().then( resolve, function ( code, result ) {
			const e = new Error( apiInfo( result ) || String( code ) );
			e.code = code;
			e.result = result;
			reject( e );
		} );
	} );
}

let rateGateUntil = 0; // shared: all workers wait behind this after a ratelimited
function sleep( ms ) { return new Promise( function ( r ) { setTimeout( r, ms ); } ); }

// Run a normalised API factory with transient-failure retry (see block comment).
function withApiRetry( factory ) {
	const MAX = 5;
	function attempt( n ) {
		const wait = Math.max( 0, rateGateUntil - Date.now() );
		return ( wait ? sleep( wait ) : Promise.resolve() )
			.then( function () { return factory(); } )
			.catch( function ( err ) {
				const code = err && err.code;
				if ( code === 'ratelimited' && n < MAX ) {
					const backoff = Math.min( 30000, 1000 * Math.pow( 2, n ) );
					rateGateUntil = Math.max( rateGateUntil, Date.now() + backoff );
					return sleep( backoff ).then( function () { return attempt( n + 1 ); } );
				}
				if ( code === 'badtoken' && n < 1 ) {
					if ( api.badToken ) { api.badToken( 'csrf' ); }
					return attempt( n + 1 );
				}
				throw err;
			} );
	}
	return attempt( 0 );
}

/* ============================================================================
 * Pre-flight validation — reject before spending a stash round-trip
 *
 * Emptiness, an accepted image extension and size are all checked BEFORE the
 * stash round-trip. The ceiling is min( 32 MB policy, $wgMaxUploadSize ) so a
 * stricter server config cannot surprise us at publish, and the 32 MB cap is
 * what lets every upload stay a single sync request (no chunking, no async).
 * ==========================================================================*/

const MAX_UPLOAD_BYTES = ( function () {
	const POLICY = 32 * 1024 * 1024;
	let server = POLICY;
	const cfg = window.mw && mw.config && mw.config.get( 'wgMaxUploadSize' );
	if ( typeof cfg === 'number' ) { server = cfg; }
	else if ( cfg && typeof cfg === 'object' ) { server = cfg[ '*' ] || cfg.file || POLICY; }
	return Math.min( POLICY, server );
}() );

const ALLOWED_EXTS = ( function () {
	const cfg = window.mw && mw.config && mw.config.get( 'wgFileExtensions' );
	if ( Array.isArray( cfg ) && cfg.length ) {
		return cfg.map( function ( e ) { return String( e ).toLowerCase(); } );
	}
	return [ 'jpg', 'jpeg', 'png', 'gif', 'webp', 'tif', 'tiff', 'svg' ];
}() );

function fmtSize( bytes ) {
	const mb = bytes / ( 1024 * 1024 );
	return ( mb >= 10 ? Math.round( mb ) : Math.round( mb * 10 ) / 10 ) + ' MB';
}

// Validate a candidate before stash. Returns null when OK, else { code, message }.
// `name` supplies the extension (a File's name, or the backend's suggestedFileName
// for a URL import); `size` comes from the File/Blob.
function validateUpload( input ) {
	const size = input.size || 0;
	if ( size === 0 ) {
		return { code: 'empty', message: 'This file is empty.' };
	}
	if ( size > MAX_UPLOAD_BYTES ) {
		return { code: 'too-large', message: 'This file is ' + fmtSize( size ) + '. The limit is ' + fmtSize( MAX_UPLOAD_BYTES ) + '.' };
	}
	const ext = extFromFilename( input.name );
	if ( ALLOWED_EXTS.indexOf( ext ) === -1 ) {
		return { code: 'bad-extension', message: '“' + ext + '” files aren’t accepted. Allowed: ' + ALLOWED_EXTS.join( ', ' ) + '.' };
	}
	return null;
}

/* ============================================================================
 * Title blacklist — reject a generated title the wiki's TitleBlacklist forbids
 * before it reaches publish. Loads mediawiki.api.titleblacklist on demand and
 * degrades to "allowed" if the extension isn't installed (mirrors UploadWizard's
 * mw.DestinationChecker). One check per distinct title; a batch shares stems.
 * ==========================================================================*/

const blacklistCache = {};
function checkTitleBlacklist( title ) {
	if ( Object.prototype.hasOwnProperty.call( blacklistCache, title ) ) {
		return Promise.resolve( blacklistCache[ title ] );
	}
	if ( !( window.mw && mw.loader ) ) { return Promise.resolve( null ); }
	const p = mw.loader.using( 'mediawiki.api.titleblacklist' ).then( function () {
		return api.isBlacklisted ? api.isBlacklisted( title ) : null;
	} ).then( function ( res ) {
		// isBlacklisted resolves false/null (ok) or a { reason, message } when hit.
		if ( !res ) { return null; }
		const reason = ( res.reason || res.message ) || 'This title isn’t allowed here.';
		return { code: 'blacklisted', message: String( reason ) };
	}, function () { return null; } );
	blacklistCache[ title ] = p;
	return p;
}

/* ============================================================================
 * Reads — Module:ImageSubjects via action=parse
 * ==========================================================================*/

/**
 * Invoke Module:ImageSubjects' single `api` entry with the given read.
 * Mirrors attraction-browser-api.js#callModule; the only differences are the
 * invoke target ({{#invoke:ImageSubjects|api|fn=<fn>|...}} — `api` is the Lua
 * function, `fn` selects the read) and the data-div class.
 *
 * @param {string} fn      - Read name: findNearbyParks | getRidesForPark |
 *                           searchAttractions | titleStem | storedImages
 * @param {Object} params  - Key/value pairs passed as template args
 * @returns {Promise<Object>}
 */
function callModule( fn, params ) {
	let invoke = '{{#invoke:ImageSubjects|api|fn=' + fn;
	for ( const [ key, val ] of Object.entries( params || {} ) ) {
		if ( val !== null && val !== undefined && val !== '' ) {
			invoke += '|' + key + '=' + val;
		}
	}
	invoke += '}}';

	return api.get( {
		action:             'parse',
		text:               invoke,
		contentmodel:       'wikitext',
		prop:               'text',
		disablelimitreport: true,
		disableeditsection: true,
		disabletoc:         true,
		wrapoutputclass:    '',
		smaxage:            0,
		maxage:             0,
	} ).then( function ( response ) {
		const html   = response.parse.text[ '*' ];
		const doc    = new DOMParser().parseFromString( html, 'text/html' );
		const dataEl = doc.querySelector( '.imagesubjects-data' );
		if ( !dataEl ) {
			throw new Error( 'ImageSubjects: no data div in parse response' );
		}
		const data = JSON.parse( dataEl.textContent.trim() );
		if ( data.error ) {
			throw new Error( 'Lua error: ' + data.error );
		}
		return data;
	} );
}

/**
 * Strip wikitext metacharacters that would break the #invoke interpolation
 * (a stray pipe or brace in a free-text search term). LIKE matching is fuzzy,
 * so dropping them is harmless. Same exposure exists in AB's `q`; we guard it.
 */
function safe( str ) {
	return String( str == null ? '' : str ).replace( /[|{}]/g, ' ' );
}

/**
 * EXIF anchor narrowing: candidate parks near a photo's GPS, nearest first.
 * @returns {Promise<Array>} [{ page, via: [{ page, name? }], dist }]
 */
function findNearbyParks( lat, lon, options ) {
	options = options || {};
	return callModule( 'findNearbyParks', {
		lat:      lat,
		lon:      lon,
		radiusKm: options.radiusKm,
	} ).then( function ( d ) { return d.parks; } );
}

/**
 * The gated ride picker for a resolved park (operating first, formerly pinned).
 * @returns {Promise<Array>} [{ page, name, status, statusRank, present, ... }]
 */
function getRidesForPark( park, options ) {
	options = options || {};
	return callModule( 'getRidesForPark', {
		park:              park,
		resolveRelocation: options.resolveRelocation ? 1 : null,
	} ).then( function ( d ) { return d.rides; } );
}

/**
 * Name search across attraction tables — the standalone / travelling / "can't
 * find the park" branch. Optional type scope; past names included by default.
 *
 * `types` is a list because one photo can show attractions of several kinds. The
 * scope is applied SERVER-side: the read is capped at 500 rows per table, so
 * filtering an unscoped search on this end would silently drop hits past the
 * cap. An empty list means every table.
 *
 * The resolved array carries a `truncated` flag when a read hit that cap. It
 * rides ON the array rather than in a wrapper object because every consumer
 * wants the rows and only one wants the flag.
 * @returns {Promise<Array>} [{ page, name, status, statusRank, park?, source }],
 *   with a `truncated` property when more matched than the cap returns
 */
function searchAttractions( query, options ) {
	options = options || {};
	// Tolerate the older single `type` — the in-place path still passes one.
	const types = options.types || ( options.type ? [ options.type ] : [] );
	return callModule( 'searchAttractions', {
		types:            types.length ? types.join( '#' ) : null,
		q:                safe( query ),
		includePastNames: options.includePastNames === false ? 0 : null,
	} ).then( function ( d ) {
		const results = d.results || [];
		if ( d.truncated ) { results.truncated = true; }
		return results;
	} );
}

/**
 * One attraction's past spells — the owners/parks it passed through before the
 * one it is under today — newest first.
 *
 * Kept OUT of searchAttractions on purpose: a stint records its own Name only
 * when the ride bore a different one, so a same-name stint is unreachable by any
 * name search, and pouring every match's stints into the results does not scale
 * ("Waltzer" would drag in ~700). The search answers "which attraction", this
 * answers "which spell of it", asked per row when the contributor opens it.
 * @param {string} page attraction page title
 * @returns {Promise<Array>} same row shape as searchAttractions' stint hits,
 *   each with `formerName: true` and its own `key`
 */
function getInstallations( page ) {
	return callModule( 'getInstallations', { page: page } )
		.then( function ( d ) { return d.results; } );
}

/**
 * The file-title stem (no NN). Kept in Lua so the format has one source.
 * @returns {Promise<string>}
 */
function titleStem( opts ) {
	return callModule( 'titleStem', {
		name: opts.name,
		park: opts.park,
		year: opts.year,
	} ).then( function ( d ) { return d.stem; } );
}

/**
 * Park name search for the Subject stage's Park picker (type-to-search).
 * @returns {Promise<Array>} [{ page, name?, country?, state?, status? }]
 */
function searchParks( query ) {
	return callModule( 'searchParks', { q: safe( query ) } )
		.then( function ( d ) { return d.results; } );
}

// Category namespace id — resolved from the wiki, 14 as the standard fallback.
const NS_CATEGORY = ( window.mw && mw.config && mw.config.get( 'wgNamespaceIds' ) &&
	mw.config.get( 'wgNamespaceIds' ).category ) || 14;

/**
 * Category name search for the Subject stage's manual "Other" category picker.
 * A plain prefix search over the Category namespace, ported from the non-OOUI
 * half of UploadWizard's uw.CategoriesDetailsWidget. `categoryinfo` gives each
 * hit's member count, shown to help the user pick an established category.
 * @returns {Promise<Array>} [{ title, count }] — `title` is the bare category
 *   name (no "Category:" prefix); `count` is total members (undefined if empty).
 */
function searchCategories( query ) {
	const q = safe( query ).trim();
	if ( !q ) { return Promise.resolve( [] ); }
	return api.get( {
		action:        'query',
		generator:     'prefixsearch',
		gpsnamespace:  NS_CATEGORY,
		gpslimit:      20,
		gpssearch:     q,
		prop:          'categoryinfo',
		formatversion: 2
	} ).then( function ( res ) {
		const pages = ( res && res.query && res.query.pages ) || [];
		return pages
			.slice()
			.sort( function ( a, b ) { return ( a.index || 0 ) - ( b.index || 0 ); } )
			.map( function ( pg ) {
				return {
					title: String( pg.title ).replace( /^[^:]+:/, '' ),
					count: pg.categoryinfo ? pg.categoryinfo.size : undefined
				};
			} );
	} );
}

/**
 * Article search for the Subject stage's company picker. A company can be a
 * park operator, a manufacturer or a brand, and no one Cargo table holds all
 * three, so this is a plain prefix search of the main namespace. Redirects are
 * followed, so a former name finds the page it moved to.
 * @returns {Promise<Array>} [{ page }] best match first
 */
function searchPages( query ) {
	const q = safe( query ).trim();
	if ( !q ) { return Promise.resolve( [] ); }
	return api.get( {
		action:        'query',
		generator:     'prefixsearch',
		gpsnamespace:  0,
		gpslimit:      10,
		gpssearch:     q,
		redirects:     1,
		formatversion: 2
	} ).then( function ( res ) {
		const pages = ( res && res.query && res.query.pages ) || [];
		const seen = {};
		return pages
			.slice()
			.sort( function ( a, b ) { return ( a.index || 0 ) - ( b.index || 0 ); } )
			.filter( function ( pg ) {
				if ( seen[ pg.title ] ) { return false; }
				seen[ pg.title ] = true;
				return true;
			} )
			.map( function ( pg ) { return { page: String( pg.title ) }; } );
	} );
}

/**
 * Does a main-namespace page with this exact title already exist? Used by the
 * manual "new park / new ride" flows to catch a collision BEFORE the name
 * becomes the photo's category and links (Coasterpedia:Manual of Style/Naming
 * convention). An article, a redirect and a disambiguation page all count as a
 * clash. Fails soft: a blocked query resolves false, so a manual add is never
 * blocked on the check.
 * @param {string} title bare main-namespace title (no "Category:" prefix)
 * @returns {Promise<boolean>}
 */
function pageExists( title ) {
	const t = String( title == null ? '' : title ).trim();
	if ( !t ) { return Promise.resolve( false ); }
	return api.get( {
		action:        'query',
		titles:        t,
		prop:          'info',
		formatversion: 2
	} ).then( function ( res ) {
		const pg = ( res && res.query && res.query.pages && res.query.pages[ 0 ] ) || null;
		// `missing` — no such page; `invalid` — not a usable title, so no real
		// clash. Anything else (incl. a redirect) is an existing page.
		return !!( pg && !pg.missing && !pg.invalid );
	} ).catch( function () { return false; } );
}

/**
 * Existing disambiguated siblings of a bare title: pages named "<title> (…)".
 * The exact title being free is not enough — once a qualifier is in use the
 * naming convention disambiguates ALL of a repeated name, so taking the bare
 * title for a second attraction leaves the two indistinguishable. Companion to
 * pageExists, with the same soft failure.
 * @param {string} title bare main-namespace title
 * @param {number} [limit] max titles to return (default 5 — enough to show)
 * @returns {Promise<string[]>} existing "<title> (qualifier)" page titles
 */
function findDisambiguations( title, limit ) {
	// Match MediaWiki's own title normalisation so the returned titles (always
	// spaced, single-spaced) compare against what was typed.
	const t = String( title == null ? '' : title ).replace( /[\s_]+/g, ' ' ).trim();
	if ( !t ) { return Promise.resolve( [] ); }
	return api.get( {
		action:        'query',
		list:          'allpages',
		apnamespace:   0,
		apprefix:      t + ' (',
		aplimit:       Math.max( 1, limit || 5 ),
		formatversion: 2
	} ).then( function ( res ) {
		const pages = ( res && res.query && res.query.allpages ) || [];
		// apprefix is a plain string prefix, so it also catches deeper titles
		// ("The Smiler (Alton Towers) model"). Keep only a single trailing
		// bracketed qualifier — a real disambiguation of this exact name.
		const re = new RegExp( '^' + t.replace( /[.*+?^${}()|[\]\\]/g, '\\$&' ) +
			' \\([^()]+\\)$', 'i' );
		return pages.map( function ( pg ) { return pg.title; } )
			.filter( function ( name ) { return re.test( name ); } );
	} ).catch( function () { return []; } );
}

/**
 * The canonical country list for the country picker, from Module:ImageSubjects
 * (which sources Module:TemplateData/values). Static, so the round-trip is done
 * once and the promise cached — every picker instance shares it.
 * @returns {Promise<string[]>}
 */
let countriesPromise = null;
function getCountries() {
	if ( !countriesPromise ) {
		countriesPromise = callModule( 'countryList', {} )
			.then( function ( d ) { return d.countries || []; } )
			.catch( function ( e ) { countriesPromise = null; throw e; } );
	}
	return countriesPromise;
}

/**
 * Render arbitrary wikitext (a licence / source notice card) to HTML for the
 * on-demand preview overlay — the same button-triggered preview MediaWiki's
 * UploadWizard shows for a custom licence, not a live keystroke render. One
 * parse per distinct string; results are cached so re-opening is instant.
 * @param {string} wikitext
 * @returns {Promise<string>} parsed HTML ('' for empty input)
 */
const previewCache = {};
function renderWikitext( wikitext ) {
	const key = String( wikitext == null ? '' : wikitext );
	if ( !key.trim() ) { return Promise.resolve( '' ); }
	if ( Object.prototype.hasOwnProperty.call( previewCache, key ) ) {
		return Promise.resolve( previewCache[ key ] );
	}
	return api.get( {
		action:             'parse',
		text:               key,
		contentmodel:       'wikitext',
		prop:               'text',
		disablelimitreport: true,
		disableeditsection: true,
		disabletoc:         true,
		wrapoutputclass:    '',
		smaxage:            0,
		maxage:             0
	} ).then( function ( response ) {
		const html = ( response.parse && response.parse.text && response.parse.text[ '*' ] ) || '';
		previewCache[ key ] = html;
		return html;
	} );
}

/* ============================================================================
 * Stash — the load-bearing first step
 *
 * Every photo is stashed the moment it enters the wizard. Stashing buys the
 * duplicate check and the server-parsed EXIF (GPS + capture date) up front, so
 * there is no client-side EXIF reader. A throwaway GUID filename keeps a
 * genuinely new image from tripping a spurious `exists` clash while the real
 * byte-identity `duplicate` warning still fires, surfaced before the user
 * invests any tagging effort. The final name is applied later, at publish.
 * ==========================================================================*/

function guid() {
	if ( window.crypto && crypto.randomUUID ) { return crypto.randomUUID(); }
	return 'x' + Date.now() + '-' + Math.random().toString( 16 ).slice( 2 );
}

function readStashResult( result ) {
	const up = result && result.upload;
	if ( !up ) { return null; }
	const warnings = up.warnings || null;
	return {
		filekey:    up.filekey || up.stashkey || null,
		duplicates: ( warnings && warnings.duplicate ) || null,
		// 'duplicate-archive' names bytes identical to a DELETED file. The value can
		// be '' for a revision-deleted match, so test presence, not truthiness;
		// null means the warning was absent.
		duplicateArchive: ( warnings && Object.prototype.hasOwnProperty.call( warnings, 'duplicate-archive' ) )
			? ( warnings[ 'duplicate-archive' ] || '' ) : null,
		warnings:   warnings,
	};
}

/**
 * Stash one blob under a GUID name. Resolves to
 * { filekey, duplicates, duplicateArchive, warnings }. A `duplicate` warning is
 * information we WANT, not a failure — the file still stashes and returns a
 * filekey — so it is read on both the resolve and the warning-rejection path.
 *
 * TODO(verify on-wiki): how mw.Api().upload surfaces stash warnings
 * (resolve-with-warnings vs reject); handled defensively here.
 */
function stashFile( blob, ext ) {
	const filename = 'stash-' + guid() + '.' + ( ext || 'jpg' );
	return stashGate( function () {
		return withApiRetry( function () {
			return apiCall( function () {
				// assert: 'user' — fail fast if the session lapsed mid-batch, rather
				// than stashing bytes nobody can publish.
				//
				// ignorewarnings is a MediaWiki BOOLEAN param: any value present, 0
				// included, reads as TRUE, and the only way to say false is to omit it.
				// `false` works because mw.Api's preprocessParameters drops false params
				// before the request (a 0 it would leave verbatim). Off matters — the
				// duplicate warning this stash exists to collect is only returned when
				// warnings aren't ignored.
				return api.upload( blob, { filename: filename, stash: 1, ignorewarnings: false, assert: 'user' } );
			} );
		} );
	} ).then(
		function ( result ) { return readStashResult( result ); },
		function ( err ) {
			// api.upload may reject WITH a stash result when the only problem is a
			// warning (duplicate / duplicate-archive) — keep it if a filekey landed.
			const r = readStashResult( err.result );
			if ( r && r.filekey ) { return r; }
			// Re-throw with a clean message and a classification flag: `permanent` for
			// a verification failure (bad/mislabeled file — unretryable, must be
			// removed), `authLost` for a lapsed session (retryable, but only once the
			// user signs back in). Neither flag = a genuine transient error.
			const e = new Error( errText( err ) );
			e.code = err && err.code;
			e.permanent = isPermanentUpload( err && err.code );
			e.authLost = isAuthLost( err && err.code );
			throw e;
		}
	);
}

/**
 * Read a stashed file's server-parsed metadata (dimensions + EXIF).
 * @returns {Promise<Object|null>} raw stashimageinfo entry
 */
function stashImageInfo( filekey ) {
	return api.get( {
		action:     'query',
		prop:       'stashimageinfo',
		siifilekey: filekey,
		siiprop:    'size|dimensions|metadata|commonmetadata',
	} ).then( function ( res ) {
		const arr = res.query && res.query.stashimageinfo;
		return ( arr && arr[ 0 ] ) || null;
	} );
}

// siifilekey cap for a non-apihighlimits user, same basis as PURGE_CHUNK.
const STASH_INFO_CHUNK = 50;
// Display width for stash previews — matches the queue/photostrip thumb size.
const STASH_THUMB_WIDTH = 150;

/**
 * Server-rendered thumbnail URLs for already-stashed files, keyed by filekey.
 *
 * The alternative, URL.createObjectURL over the blob, pins the FULL-SIZE
 * original in memory until revoked — at album scale, gigabytes of originals held
 * to draw 150px previews. A stash thumb costs nothing client-side:
 * Special:UploadStash serves it from the copy the server already has, and the
 * <img> authenticates with the user's own session.
 *
 * Never rejects — a filekey whose thumb cannot be rendered is simply absent from
 * the map, and callers treat that as "no preview".
 *
 * TODO(verify on-wiki): two assumptions. (1) stashimageinfo entries come back in
 * siifilekey order with none omitted — they carry no filekey of their own, so
 * the zip below has nothing to key on. (2) an expired filekey is reported
 * per-entry rather than failing the whole query. Both are cosmetic only.
 *
 * @param {string[]} filekeys
 * @param {number} [width] display width in px
 * @returns {Promise<Object>} { [filekey]: thumburl }
 */
function stashThumbUrls( filekeys, width ) {
	const uniq = Array.from( new Set( ( filekeys || [] ).filter( Boolean ) ) );
	const out = {};
	if ( !uniq.length ) { return Promise.resolve( out ); }
	const chunks = [];
	for ( let i = 0; i < uniq.length; i += STASH_INFO_CHUNK ) {
		chunks.push( uniq.slice( i, i + STASH_INFO_CHUNK ) );
	}
	return runPool( chunks, 2, function ( chunk ) {
		return apiCall( function () {
			return api.get( {
				action:        'query',
				prop:          'stashimageinfo',
				siifilekey:    chunk.join( '|' ),
				siiprop:       'url',
				siiurlwidth:   width || STASH_THUMB_WIDTH,
				formatversion: 2
			} );
		} ).then( function ( res ) {
			// Entries come back in request order, so zip them back onto the chunk —
			// stashimageinfo entries don't echo their own filekey.
			const arr = ( res && res.query && res.query.stashimageinfo ) || [];
			chunk.forEach( function ( key, i ) {
				const entry = arr[ i ];
				if ( entry && entry.thumburl ) { out[ key ] = entry.thumburl; }
			} );
		} ).catch( function () {} );
	} ).then( function () { return out; } );
}

/**
 * A small local preview for a picked file, without ever decoding the original at
 * full resolution.
 *
 * Handing URL.createObjectURL( file ) to an <img> looks free but is not: the
 * browser decodes the WHOLE bitmap to paint it, so a 24MP photo becomes a ~96MB
 * surface to fill a 2.5em box. createImageBitmap downsamples DURING decode, off
 * the main thread, so the full-size bitmap never exists.
 *
 * Returns a data URL rather than an object URL: at 150px the string is a few KB
 * and needs no revoke, so previews cannot leak the way a missed
 * revokeObjectURL does.
 *
 * Never rejects — resolves null when the browser cannot do it (older Safari
 * predates resizeWidth) or the file is not a decodable image, and callers fall
 * back to a stash thumb.
 *
 * @param {Blob} blob
 * @param {number} [width] target width in px
 * @returns {Promise<string|null>} data URL, or null
 */
function makeThumbDataUrl( blob, width ) {
	const w = width || STASH_THUMB_WIDTH;
	if ( !blob || typeof createImageBitmap !== 'function' ) { return Promise.resolve( null ); }
	// imageOrientation honours EXIF so portrait shots don't preview sideways.
	// A browser that ignores resizeWidth still returns a correct full-size bitmap,
	// which the canvas scale below handles — slower, but never wrong.
	return createImageBitmap( blob, {
		resizeWidth:      w,
		resizeQuality:    'medium',
		imageOrientation: 'from-image'
	} ).then( function ( bmp ) {
		try {
			const scale  = Math.min( 1, w / bmp.width );
			const canvas = document.createElement( 'canvas' );
			canvas.width  = Math.max( 1, Math.round( bmp.width * scale ) );
			canvas.height = Math.max( 1, Math.round( bmp.height * scale ) );
			const ctx = canvas.getContext( '2d' );
			// Flatten onto white first: the JPEG below has no alpha channel, so a
			// transparent PNG would otherwise preview as a black box.
			ctx.fillStyle = '#fff';
			ctx.fillRect( 0, 0, canvas.width, canvas.height );
			ctx.drawImage( bmp, 0, 0, canvas.width, canvas.height );
			return canvas.toDataURL( 'image/jpeg', 0.8 );
		} finally {
			bmp.close();
		}
	} ).catch( function () { return null; } );
}

/**
 * Pull GPS + capture date out of a stashimageinfo entry into the record's exif
 * shape { gps: { lat, lon } | null, date: 'YYYY-MM-DD' | null }.
 * TODO(verify on-wiki): EXIF field names/formats vary by image and MW version
 * (commonmetadata usually decimalises GPS; raw metadata can be rationals).
 * Best-effort against commonmetadata first.
 */
function parseRational( v ) {
	if ( v === null || v === undefined || v === '' ) { return null; }
	const s = String( v );
	const m = s.match( /^(-?\d+(?:\.\d+)?)\s*\/\s*(\d+(?:\.\d+)?)$/ );
	if ( m ) {
		const den = parseFloat( m[ 2 ] );
		return den ? parseFloat( m[ 1 ] ) / den : null;
	}
	const n = parseFloat( s );
	return isNaN( n ) ? null : n;
}

// Resolve a GPS axis to a signed decimal. Raw EXIF gives an unsigned magnitude
// plus a hemisphere ref (W/S negative); commonmetadata usually gives an already-
// signed decimal with NO ref. So only let the ref impose a sign when it is
// actually present — otherwise trust the value's own sign. Stripping the sign
// unconditionally with Math.abs() and relying on a (missing) ref is what flipped
// western longitudes positive, e.g. a UK photo matching a Belgian park.
function applyGpsRef( value, ref, negativeRef ) {
	if ( isNaN( value ) ) { return NaN; }
	const r = String( ref ).toUpperCase();
	const positiveRef = negativeRef === 'W' ? 'E' : 'N';
	if ( r === negativeRef ) { return -Math.abs( value ); }
	if ( r === positiveRef ) { return Math.abs( value ); }
	return value; // no recognised ref → keep the value's own sign
}

// Human nouns for a subject type, for "Unidentified X" titles and categories.
const TYPE_NOUNS = { coaster: 'Coaster', ride: 'Ride', 'water slide': 'Water Slide' };
// `park` and `notsure` are plural-only and deliberately absent from TYPE_NOUNS,
// which drives the "Unidentified <noun> (<Park>)" title — that only fires when
// the park IS known (where a park photo titles as the park itself) and never
// applies to "not sure" photos.
//   • park    → "Pictures of unidentified parks [in <Country>]"
//   • notsure → "Pictures of unidentified subjects" (no park/country step, so
//               no country suffix) — the catch-all when the contributor cannot
//               say what the photo even shows.
const TYPE_NOUNS_PLURAL = {
	coaster: 'coasters', ride: 'rides', 'water slide': 'water slides',
	park: 'parks', notsure: 'subjects'
};

function extractGeo( info ) {
	const out = { gps: null, date: null, heading: null };
	if ( !info ) { return out; }
	const map = {};
	[].concat( info.commonmetadata || [], info.metadata || [] ).forEach( function ( f ) {
		if ( f && f.name && map[ f.name ] === undefined ) { map[ f.name ] = f.value; }
	} );

	const lat = parseFloat( map.GPSLatitude );
	const lon = parseFloat( map.GPSLongitude );
	if ( !isNaN( lat ) && !isNaN( lon ) ) {
		out.gps = {
			lat: applyGpsRef( lat, map.GPSLatitudeRef, 'S' ),
			lon: applyGpsRef( lon, map.GPSLongitudeRef, 'W' ),
		};
	}

	// Camera direction. EXIF often stores it as a rational "num/den"; parseFloat
	// alone would take just the numerator (287798 rather than 143.9…).
	const dir = parseRational( map.GPSImgDirection );
	if ( dir !== null ) { out.heading = Math.round( dir * 100 ) / 100; }

	// DateTimeOriginal ONLY — the moment the shutter fired. Nothing may stand in
	// for it. DateTime (EXIF ModifyDate) is a trap as a fallback: it equals
	// DateTimeOriginal on a camera original, but the only files where it actually
	// FIRES are those that lost DateTimeOriginal by passing through software that
	// dropped the Exif SubIFD — exactly the case where its value is the edit date.
	//
	// A wrong date is worse than none, because the year is baked into the
	// published filename, so correcting it needs a page move.
	const raw = map.DateTimeOriginal;
	if ( typeof raw === 'string' ) {
		const m = raw.match( /^(\d{4})[:-](\d{2})[:-](\d{2})/ );
		if ( m ) { out.date = m[ 1 ] + '-' + m[ 2 ] + '-' + m[ 3 ]; }
	}
	return out;
}

/* ============================================================================
 * Title de-confliction — NN owned client-side, zero-padded
 *
 * titleStem (Lua) gives the stem; NN and clash-resolution live here because
 * same-batch siblings are stashed under GUIDs and invisible to any query until
 * publish. Allocate every number up front against existing titles AND earlier
 * in-batch siblings; never publish-then-requery.
 * ==========================================================================*/

const NN_PAD = 2;

// Characters MediaWiki forbids outright in a page title ($wgLegalTitleChars,
// plus the bidi overrides Title rejects). Unlike ':' '/' '\' below there is no
// rewrite — a title containing one is not a title at all and every API call
// fails with `invalidtitle`. An attraction's Name is free text and may contain
// one ("#LikeMe Coaster", whose article lives at "LikeMe Coaster" for the same
// reason), so they are dropped and the leftover whitespace tidied.
const ILLEGAL_TITLE_CHARS = /[#<>[\]|{}\u{200E}\u{200F}\u{202A}-\u{202E}]/gu;

// Mirror MediaWiki's wfStripIllegalFilenameChars ($wgIllegalFileChars): the File
// namespace silently rewrites ':', '/' and '\' to '-' at upload. Article titles
// keep a slash ("Wild- und Freizeitpark Klotten/Cochem" is a real page), but a
// file derived from one must not, or the stem we scan, allocate and link under
// diverges from what MediaWiki stores. That dead-links Finish and blinds NN
// de-confliction, which then re-hands-out a taken number and clobbers a file.
function fileSafeStem( stem ) {
	return String( stem == null ? '' : stem )
		.replace( ILLEGAL_TITLE_CHARS, '' )
		.replace( /[:/\\]/g, '-' )
		.replace( /\s+/g, ' ' )
		.trim();
}

const TYPE_LABELS = {
	coaster:       'Roller coaster',
	ride:          'Ride',
	'water slide': 'Water slide',
	park:          'Park',
	other:         'Other'
};

// A logo is its own Images.Type, written alone. The kind it belongs to (a
// coaster's logo, a park's) is not added beside it: every photo surface filters
// on `Type HOLDS NOT "Logo"`, but a count of `Type HOLDS "Roller coaster"` would
// take the logo in. Kept out of TYPE_LABELS so subjectFromParams still reads an
// existing page's Logo as a label to carry through, not a cascade answer.
const LOGO_TYPE = 'Logo';

// The buckets the wiki already files its logos in, by whose logo it is. "Other"
// has none: there is no bucket to guess, so the contributor picks one.
const LOGO_CATEGORIES = {
	coaster:       'Category:Coaster logos',
	ride:          'Category:Ride logos',
	'water slide': 'Category:Water slide logos',
	park:          'Category:Park logos',
	company:       'Category:Company logos'
};
const RIDE_KINDS = { coaster: true, ride: true, 'water slide': true };

// The extension a photo must publish under.
//
// `stashExt` is authoritative and preferred whenever present: it is the
// extension the bytes were actually STASHED as. A URL/album photo's `name` is
// the SOURCE'S TITLE and usually carries no extension, so falling back to it
// publishes every fetched PNG, GIF and WebP as `.jpg` — and MediaWiki re-checks
// mime against extension at unstash, failing the upload at the last step.
//
// A local pick has no stashExt (its File name is the real thing) and reads its
// name instead.
function extForPhoto( photo ) {
	if ( photo.stashExt ) { return String( photo.stashExt ).toLowerCase(); }
	const m = String( photo.name || '' ).match( /\.([a-z0-9]{2,5})(?:\?|#|$)/i );
	return m ? m[ 1 ].toLowerCase() : 'jpg';
}

// Title identity: ride → "Ride (Park) YYYY"; park-only → "Park YYYY"; else
// "Unidentified photo YYYY". The park uses its _pageTitle, not its display Name,
// so same-named parks stay distinct — MediaWiki already disambiguates the pages,
// and the auto-category uses the same title. Year comes from the entered/EXIF
// date and is omitted entirely when there is none (never the current year).
// A photo can depict several attractions (e.g. three water slides). Normalise
// to a list, tolerating an older single `ride`.
function ridesOf( s ) {
	if ( Array.isArray( s.rides ) ) { return s.rides.filter( Boolean ); }
	return s.ride ? [ s.ride ] : [];
}

// …and those attractions need not share a kind: one frame can hold a coaster
// and the flat ride next to it. `types` is the list the Subject stage records;
// a single `type` string is the older shape (and still what Module:ImageGallery
// hands the in-place path, where the infobox IS the kind), so both are read.
function typesOf( s ) {
	if ( Array.isArray( s.types ) ) { return s.types.filter( Boolean ); }
	return s.type ? [ s.type ] : [];
}

/**
 * A ride's name with a park disambiguator taken off, for titling.
 *
 * An attraction's PAGE is often disambiguated by its park, and titleStem appends
 * the park again — "Sky Coaster (X) (X) 2026". A roster pick carries the
 * undisambiguated display Name and never hits this; a hand-added ride, and every
 * ride the file-page editor reconstructs from `attraction=`, carries the page
 * title and does.
 *
 * Only a parenthetical that IS the park is dropped. Any other is part of how the
 * ride is told apart: "Wild Mouse (1958)" must keep its year.
 *
 * @param {string} rideName
 * @param {Object} park the subject's park
 * @return {string}
 */
function stripParkDisambiguator( rideName, park ) {
	const m = /^(.*\S)\s*\(([^()]*)\)\s*$/.exec( safe( rideName ) );
	if ( !m || !park ) { return rideName; }
	const norm = function ( v ) { return safe( v ).replace( /\s+/g, ' ' ).trim().toLowerCase(); };
	const inner = norm( m[ 2 ] );
	// Both forms: a park's own page may be disambiguated where its display name
	// is not, and a ride may be named after either.
	if ( inner && ( inner === norm( park.page ) || inner === norm( park.name ) ) ) {
		return m[ 1 ];
	}
	return rideName;
}

function titleArgsFor( photo ) {
	const s = photo.subject || {};
	if ( s.logo ) { return logoTitleArgs( s ); }
	const d = photo.details || {};
	const exif = photo.exif || {};
	const rides = ridesOf( s );
	// Several attractions in one photo title as "Ride A & Ride B & …".
	const rideName = rides
		.map( function ( r ) { return stripParkDisambiguator( r.name || r.page, s.park ); } )
		.filter( Boolean )
		.join( ' & ' );
	const parkName = s.park && ( s.park.page || s.park.name );
	let name = null, park = null;
	if ( rideName ) {
		name = rideName;
		park = parkName || null;
	} else if ( parkName ) {
		// "Unidentified <noun>" needs ONE noun to be a title. A photo tagged with
		// several kinds and no attraction named ("there's a coaster and a flat ride
		// in this, no idea which") has no such noun — "Unidentified Coaster & Ride"
		// reads as a single ride called that. It titles by park instead, which is
		// the one thing about it that is actually known.
		const kinds = typesOf( s );
		const noun = kinds.length === 1 ? TYPE_NOUNS[ kinds[ 0 ] ] : null;
		if ( noun ) { name = 'Unidentified ' + noun; park = parkName; }
		else { name = parkName; }
	}
	const year = ( d.date || exif.date || '' ).slice( 0, 4 );
	return { name: name, park: park, year: year };
}

// A logo titles as whatever it is the logo of, with no year: when a logo was
// uploaded says nothing about when it was in use. "Montu (Busch Gardens Tampa)",
// "Loro Parque", "Six Flags"; stemFor adds " logo".
function logoTitleArgs( s ) {
	const kind = typesOf( s )[ 0 ];
	const parkName = s.park && ( s.park.page || s.park.name );
	if ( kind === 'company' ) {
		return { name: ( s.company && ( s.company.name || s.company.page ) ) || null, park: null, year: '' };
	}
	if ( kind === 'park' ) { return { name: parkName || null, park: null, year: '' }; }
	if ( RIDE_KINDS[ kind ] ) {
		const rideName = ridesOf( s )
			.map( function ( r ) { return stripParkDisambiguator( r.name || r.page, s.park ); } )
			.filter( Boolean )
			.join( ' & ' );
		if ( rideName ) { return { name: rideName, park: parkName || null, year: '' }; }
		return { name: parkName ? 'Unidentified ' + TYPE_NOUNS[ kind ] : null, park: parkName || null, year: '' };
	}
	return { name: null, park: null, year: '' };
}

// Camera-default prefixes MediaWiki refuses with a `bad-prefix` warning: the
// core default of MediaWiki:Filename-prefix-blacklist, which this wiki does not
// override. Compared case-sensitively against the underscore form, as core does.
const CAMERA_PREFIXES = [ 'CIMG', 'DSC_', 'DSCF', 'DSCN', 'DUW', 'IMG', 'JD', 'MGP', 'PICT' ];
// Leaves room for " NN.ext" under MediaWiki's 240-byte limit, with multi-byte text.
const KEPT_NAME_MAX = 150;

// The name a "Something else" photo keeps: the contributor's own file name, or
// the source's title for a fetched photo, without its extension. Nothing about
// the subject is known to title it by, so the original is better than
// "Unidentified photo". Null when there is no usable name: another subject, a
// logo, a bare URL, or a camera default that MediaWiki would refuse.
function keptNameFor( photo ) {
	const s = photo.subject || {};
	const kinds = typesOf( s );
	if ( s.logo || kinds.length !== 1 || kinds[ 0 ] !== 'other' ) { return null; }
	const raw = String( photo.name == null ? '' : photo.name ).trim();
	if ( !raw || /^[a-z][a-z0-9+.-]*:\/\//i.test( raw ) ) { return null; }
	let name = fileSafeStem( raw.replace( /\.(jpe?g|png|gif|webp|tiff?|heic|heif|svg)$/i, '' ) );
	if ( name.length > KEPT_NAME_MAX ) {
		const cut = name.slice( 0, KEPT_NAME_MAX );
		name = ( cut.lastIndexOf( ' ' ) > 40 ? cut.slice( 0, cut.lastIndexOf( ' ' ) ) : cut ).trim();
	}
	if ( !name ) { return null; }
	const dbkey = ( name.charAt( 0 ).toUpperCase() + name.slice( 1 ) ).replace( / /g, '_' );
	if ( CAMERA_PREFIXES.some( function ( p ) { return dbkey.indexOf( p ) === 0; } ) ) { return null; }
	return name;
}

// The title stem for a photo, before its NN. Every path that names a file goes
// through here, so a logo cannot be titled one way in Details and published
// under another.
function stemFor( photo ) {
	const kept = keptNameFor( photo );
	if ( kept ) { return Promise.resolve( kept ); }
	const args = titleArgsFor( photo );
	if ( !( photo.subject && photo.subject.logo ) ) { return titleStem( args ); }
	if ( !args.name ) { return Promise.resolve( 'Unidentified logo' ); }
	return titleStem( args ).then( function ( stem ) { return stem + ' logo'; } );
}

// Which NN are already taken on-wiki for each stem (File namespace prefix scan).
function existingTitlesFor( stems ) {
	const map = {};
	const uniq = [];
	stems.forEach( function ( s ) { if ( uniq.indexOf( s ) === -1 ) { uniq.push( s ); } } );

	function forStem( stem ) {
		map[ stem ] = {};
		function page( apcontinue ) {
			const params = {
				action: 'query', list: 'allpages',
				apnamespace: 6, apprefix: stem + ' ', aplimit: 'max'
			};
			if ( apcontinue ) { params.apcontinue = apcontinue; }
			return api.get( params ).then( function ( res ) {
				const pages = ( res.query && res.query.allpages ) || [];
				pages.forEach( function ( pg ) {
					const t = pg.title.replace( /^[^:]+:/, '' ); // drop "File:"
					if ( t.indexOf( stem + ' ' ) === 0 ) {
						const m = t.slice( stem.length + 1 ).match( /^(\d+)\./ );
						if ( m ) { map[ stem ][ parseInt( m[ 1 ], 10 ) ] = true; }
					}
				} );
				if ( res.continue && res.continue.apcontinue ) {
					return page( res.continue.apcontinue );
				}
			} );
		}
		return page();
	}

	return uniq.reduce( function ( chain, stem ) {
		return chain.then( function () { return forStem( stem ); } );
	}, Promise.resolve() ).then( function () { return map; } );
}

// Assign each item a clash-free 'stem NN.ext' against the `taken` map (mutated as
// each number is reserved). A user-edited title (photo.details.title) bypasses
// allocation and is used verbatim. The reserve step (read next-free n, mark it)
// is synchronous with no await, so it stays atomic even when publish reallocates
// concurrently. Mutates items with `.filename`.
function assignTitles( items, taken ) {
	const cursor = {};
	const bareUsed = {};
	items.forEach( function ( it ) {
		const ov = it.photo.details && it.photo.details.title;
		if ( ov ) { it.filename = fileSafeStem( ov ) + '.' + it.ext; return; }
		// A kept original name goes out as it is, unless that file exists or a
		// batch sibling got there first; then it numbers like any other stem.
		if ( it.keep && !it.bareTaken && !bareUsed[ titleKey( it.stem + '.' + it.ext ) ] ) {
			bareUsed[ titleKey( it.stem + '.' + it.ext ) ] = true;
			it.filename = it.stem + '.' + it.ext;
			return;
		}
		const set = taken[ it.stem ] || ( taken[ it.stem ] = {} );
		let n = cursor[ it.stem ] || 1;
		while ( set[ n ] ) { n++; }
		set[ n ] = true;
		cursor[ it.stem ] = n + 1;
		it.filename = it.stem + ' ' + String( n ).padStart( NN_PAD, '0' ) + '.' + it.ext;
	} );
	return items;
}

// Allocate the batch against existing on-wiki titles. Resolves to { items, taken }
// — `taken` is kept so the publish path can reserve a fresh number if a title is
// taken out from under us between this scan and the actual upload (a real race,
// since same-batch siblings are invisible to allpages until published).
function allocateTitles( items ) {
	const stems = items
		.filter( function ( it ) { return !( it.photo.details && it.photo.details.title ); } )
		.map( function ( i ) { return i.stem; } );
	const kept = items.filter( function ( it ) { return it.keep; } );
	const bareCheck = kept.length ?
		existingFileTitles( kept.map( function ( it ) { return 'File:' + it.stem + '.' + it.ext; } ) ) :
		Promise.resolve( function () { return false; } );
	return Promise.all( [ existingTitlesFor( stems ), bareCheck ] ).then( function ( r ) {
		const taken = r[ 0 ];
		kept.forEach( function ( it ) { it.bareTaken = r[ 1 ]( 'File:' + it.stem + '.' + it.ext ); } );
		assignTitles( items, taken );
		return { items: items, taken: taken };
	} );
}

// Reserve the next free NN for an item whose title collided at publish, mutating
// `taken`. Synchronous (no await) so concurrent workers can't grab the same
// number. Returns false when the title can't be auto-reallocated (user-chosen).
function reallocateTitle( it, taken ) {
	if ( !it.stem ) { return false; }
	const set = taken[ it.stem ] || ( taken[ it.stem ] = {} );
	const cur = String( it.filename ).slice( it.stem.length + 1 ).match( /^(\d+)\./ );
	if ( cur ) { set[ parseInt( cur[ 1 ], 10 ) ] = true; } // burn the collided number
	let n = 1;
	while ( set[ n ] ) { n++; }
	set[ n ] = true;
	it.filename = it.stem + ' ' + String( n ).padStart( NN_PAD, '0' ) + '.' + it.ext;
	return true;
}

// The full title (stem + next-free NN, no extension) for the editable Details
// field. Ignores same-batch siblings — Finish's allocation de-conflicts those
// for any title the user didn't hand-edit.
function previewTitle( photo ) {
	return stemFor( photo ).then( function ( rawStem ) {
		const stem = fileSafeStem( rawStem );
		return existingTitlesFor( [ stem ] ).then( function ( taken ) {
			const set = taken[ stem ] || {};
			let n = 1;
			while ( set[ n ] ) { n++; }
			return stem + ' ' + String( n ).padStart( NN_PAD, '0' );
		} );
	} );
}

/* ============================================================================
 * Remote source bytes — same-origin /imagefetch (URL/album photos)
 *
 * POST { url, csrfToken } to the same-origin fetch service — cookie-authed like
 * any other same-origin call, with the CSRF token as defence in depth. The
 * backend classifies the URL itself: an album resolves to a JSON `{ items }`
 * list of single-item URLs, anything else to raw bytes, so the caller never has
 * to sniff the URL shape.
 * ==========================================================================*/

function decodeBase64Utf8( b64 ) {
	const binary = atob( b64 );
	const bytes  = new Uint8Array( binary.length );
	for ( let i = 0; i < binary.length; i++ ) { bytes[ i ] = binary.charCodeAt( i ); }
	return new TextDecoder( 'utf-8' ).decode( bytes );
}

// The metadata header is serialized with JsonSerializerOptions.Web, so its keys
// are camelCase — same as the collection JSON and every other response on the
// endpoint. Call sites pass the C# FetchResult record's PascalCase property name
// for readability; this maps it to the camelCase key that's actually on the wire.
function pick( obj, key ) {
	if ( !obj ) { return undefined; }
	return obj[ key.charAt( 0 ).toLowerCase() + key.slice( 1 ) ];
}

// Errors come back as RFC 7807 ProblemDetails (application/problem+json) — the
// human message is in `detail`; `title` is the generic status phrase. Read
// detail first, fall back to title, then a status-coded generic.
function imagefetchErrorFrom( res ) {
	return res.json().then(
		function ( body ) {
			const msg = body && ( body.detail || body.title );
			return new Error( msg || ( 'Couldn’t fetch the photo (' + res.status + ')' ) );
		},
		function () { return new Error( 'Couldn’t fetch the photo (' + res.status + ')' ); }
	);
}

/**
 * @param {string} url - a Flickr / Wikimedia Commons / Geograph link, single
 *   photo or album/category.
 * @returns {Promise<Object>} `{ kind: 'collection', items: [{ url, title, thumbUrl }] }`
 *   or `{ kind: 'item', blob, metadata }`.
 */
function fetchRemote( url ) {
	return api.getToken( 'csrf' ).then( function ( csrfToken ) {
		return fetch( '/imagefetch', {
			method:      'POST',
			credentials: 'same-origin',
			headers:     { 'Content-Type': 'application/json' },
			body:        JSON.stringify( { url: url, csrfToken: csrfToken } )
		} );
	} ).then( function ( res ) {
		// Errors first: any non-2xx is a ProblemDetails body (application/problem+json,
		// so it never matches the application/json collection check below anyway).
		if ( !res.ok ) {
			return imagefetchErrorFrom( res ).then( function ( err ) { throw err; } );
		}
		const contentType = res.headers.get( 'Content-Type' ) || '';
		// A collection (album/category) is the only JSON success response; a single
		// item comes back as raw image bytes with metadata in the header.
		if ( contentType.indexOf( 'application/json' ) === 0 ) {
			return res.json().then( function ( body ) {
				return { kind: 'collection', items: body.items || [] };
			} );
		}
		const metaHeader = res.headers.get( 'X-ImageFetch-Metadata' );
		const metadata    = metaHeader ? JSON.parse( decodeBase64Utf8( metaHeader ) ) : {};
		return res.arrayBuffer().then( function ( buf ) {
			return {
				kind:     'item',
				blob:     new Blob( [ buf ], { type: contentType || 'application/octet-stream' } ),
				metadata: metadata
			};
		} );
	} );
}

/**
 * A remote link reduced to an identity, so one paste can be compared against
 * another. Scheme, a leading `www.`, host case, a trailing slash and a #fragment
 * are all noise and come off. Path case and the query string are KEPT: a Commons
 * title is case-sensitive past its first letter, and a query can name the photo
 * outright.
 *
 * Conservative by design — it declares two links the same only when they plainly
 * are. The stronger check is the canonical `SourceUrl` the backend resolves a
 * paste to, compared with this same function.
 */
function remoteUrlKey( url ) {
	let s = String( url == null ? '' : url ).trim()
		.replace( /^[a-z][a-z0-9+.-]*:\/\//i, '' )   // scheme
		.replace( /#.*$/, '' )                        // fragment
		.replace( /\/+$/, '' );                       // trailing slash(es)
	const cut = s.search( /[/?]/ );
	const host = ( cut === -1 ? s : s.slice( 0, cut ) ).toLowerCase().replace( /^www\./, '' );
	return host ? host + ( cut === -1 ? '' : s.slice( cut ) ) : '';
}

// Whether two remote links name the same thing. Two empties are NOT a match —
// a record with no source URL (every local pick) must never collide with one.
function sameRemoteUrl( a, b ) {
	const ka = remoteUrlKey( a );
	return !!ka && ka === remoteUrlKey( b );
}

/* ============================================================================
 * Handover — photos another site sends in through `?iw-url=`
 *
 * An external tool (an admin's article generator, today) that has already found
 * a free photo links here with the source pages in `iw-url`, wrapped in
 * Special:UserLogin?returnto=<page>&returntoquery=<those params> so an expired
 * session signs in first and comes back with them intact.
 *
 * Several links go in ONE `iw-url`, a newline between each — not a repeated
 * key. The login redirect rebuilds returntoquery with wfCgiToArray()
 * (LoginHelper::showReturnToPage), which parses it the PHP way: a repeated key
 * overwrites, so `iw-url=A&iw-url=B` arrives as `iw-url=B` alone. A URL never
 * holds a raw newline, so the separator can't collide with one. Repeated keys
 * are still read, for a direct link that never passes through the login. The wizard opens
 * pre-filled with those links; nothing is ever PUBLISHED by the link alone — the
 * user still reviews Details and presses Upload.
 *
 * Only the reading and clearing live here. The per-link refusals (not a link,
 * an album, over the limit) belong to the Upload stage, which has the queue to
 * check them against and the surface to say them on.
 * ==========================================================================*/

const HANDOVER_PARAM = 'iw-url';

/**
 * The links in `iw-url` on a query string — newline-separated within a value,
 * and across repeated keys — trimmed, empties dropped, and exact repeats
 * collapsed: a link written twice is one intent, not a refusal worth showing.
 * Order is kept: it becomes queue order, and so the NN numbering.
 *
 * @param {string} search - a location.search (leading `?` optional)
 * @returns {string[]}
 */
function readHandover( search ) {
	const seen = new Set();
	return new URLSearchParams( search || '' ).getAll( HANDOVER_PARAM )
		.reduce( function ( all, v ) { return all.concat( v.split( /[\r\n]+/ ) ); }, [] )
		.map( function ( v ) { return v.trim(); } )
		.filter( function ( v ) {
			if ( !v || seen.has( v ) ) { return false; }
			seen.add( v );
			return true;
		} );
}

/**
 * The same query string with every `iw-url` removed and anything else (MediaWiki's
 * own `title=`, when the login redirect used index.php) left alone. '' when
 * nothing is left.
 *
 * @param {string} search
 * @returns {string} with its leading `?`, or ''
 */
function withoutHandover( search ) {
	const params = new URLSearchParams( search || '' );
	params.delete( HANDOVER_PARAM );
	const rest = params.toString();
	return rest ? '?' + rest : '';
}

/**
 * Take the handover off the address bar once the wizard has it. Not tidiness:
 * the in-place dialog RELOADS the page after a publish, and a reload that still
 * carries the links would open the wizard on the photos that were just uploaded.
 */
function clearHandover() {
	if ( !window.history || !history.replaceState ) { return; }
	const search = withoutHandover( location.search );
	if ( search === location.search ) { return; }
	history.replaceState( history.state, '', location.pathname + search + location.hash );
}

/**
 * The query string to carry the handover somewhere else (the full wizard page,
 * when the article has no subject to preset).
 *
 * @param {string[]} urls
 * @returns {string} without a leading `?`
 */
function handoverQuery( urls ) {
	// The same one-value form the other site is asked to send (see above), so
	// there is only ever one shape to support.
	const params = new URLSearchParams();
	params.set( HANDOVER_PARAM, urls.join( '\n' ) );
	return params.toString();
}

/**
 * Why a handed-over value can't be fetched at all, or '' when it can. Only the
 * shape is judged here — whether /imagefetch knows the site is its own call.
 * A query string is text anyone can write, so anything but a plain web link is
 * refused before it reaches the fetch service.
 *
 * @param {string} value
 * @returns {string}
 */
function handoverRefusal( value ) {
	let parsed;
	try {
		parsed = new URL( value );
	} catch ( e ) {
		return 'That isn’t a link.';
	}
	if ( parsed.protocol !== 'https:' && parsed.protocol !== 'http:' ) {
		return 'Only web (http or https) links can be imported.';
	}
	return '';
}

// The extension to stash a fetched blob under, from the backend's suggested name.
function extFromFilename( name ) {
	const m = String( name || '' ).match( /\.([a-z0-9]{2,5})(?:\?|#|$)/i );
	return m ? m[ 1 ].toLowerCase() : 'jpg';
}

// Pixel size of an image blob, or null when the browser can't decode it.
function imageSizeOf( blob ) {
	if ( !blob || typeof createImageBitmap !== 'function' ) { return Promise.resolve( null ); }
	return createImageBitmap( blob ).then( function ( bmp ) {
		const size = { width: bmp.width, height: bmp.height };
		if ( bmp.close ) { bmp.close(); }
		return size;
	}, function () { return null; } );
}

// How a found photo's original compares with the uploader's copy of it:
// 'larger' (same shape, clearly bigger: a saved preview), 'reshaped' (bigger
// but a different shape, so maybe cropped), or null (nothing to gain).
// Orientation is ignored, since EXIF rotation can swap one side for the other.
const ORIGINAL_MIN_GAIN = 1.25;   // long edge
const ORIGINAL_SHAPE_TOLERANCE = 0.02;
function compareToOriginal( own, orig ) {
	if ( !own || !orig || !own.width || !own.height || !orig.width || !orig.height ) { return null; }
	const ownLong = Math.max( own.width, own.height ), origLong = Math.max( orig.width, orig.height );
	if ( origLong < ownLong * ORIGINAL_MIN_GAIN ) { return null; }
	const ownRatio = ownLong / Math.min( own.width, own.height );
	const origRatio = origLong / Math.min( orig.width, orig.height );
	return Math.abs( origRatio - ownRatio ) / ownRatio <= ORIGINAL_SHAPE_TOLERANCE ? 'larger' : 'reshaped';
}

// A fetched photo's exif-shaped geo/date, straight off the resolved metadata —
// authoritative (it's what the source site itself reports), so this is used
// instead of re-deriving it from the re-uploaded stash copy.
function exifFromMetadata( metadata ) {
	const lat = parseFloat( pick( metadata, 'Latitude' ) );
	const lon = parseFloat( pick( metadata, 'Longitude' ) );
	let date = null;
	const raw = pick( metadata, 'Date' );
	if ( typeof raw === 'string' ) {
		const m = raw.match( /^(\d{4})[:-](\d{2})[:-](\d{2})/ );
		if ( m ) { date = m[ 1 ] + '-' + m[ 2 ] + '-' + m[ 3 ]; }
	}
	return { gps: ( !isNaN( lat ) && !isNaN( lon ) ) ? { lat: lat, lon: lon } : null, date: date, heading: null };
}

/**
 * A fetched photo's resolved `source`, in the same shape buildSource() (image-
 * wizard-source.js) produces for the manual "found" flow, so buildFilePageText
 * treats both identically and Details/Finish need no fetched-vs-manual branching.
 *
 * A pure passthrough: the /imagefetch backend is the single source of truth for
 * URL-imported provenance. It resolves the source, normalises the licence to the
 * Cargo `Licence` short, and emits the finished notice cards. We map its
 * metadata onto the source shape and derive nothing — no host sniffing, no
 * licence table. (The manual flow still owns its LICENCE_MAP/SOURCES; those are
 * user-declared, not fetched.)
 */
function buildFetchedSource( metadata ) {
	const label = pick( metadata, 'Source' ) || 'unknown';
	return {
		kind:    'fetched',
		// The one derived field, and only so the upload can be change-tagged: the
		// backend reports a label, not a catalogue key. Null when the label isn't in
		// the catalogue, which costs the upload its provenance tag and nothing else.
		sourceId: sourceIdFromLabel( label ),
		source:  label,
		author:  pick( metadata, 'Author' ) || '',
		license: pick( metadata, 'License' ) || 'unsure',
		url:     pick( metadata, 'SourceUrl' ) || '',
		cards:   pick( metadata, 'Cards' ) || [],
		bypass:  false
	};
}

/* ============================================================================
 * Publish — unstash into the allocated name, edge in the page text
 *
 * The edge is authored as the File page's initial wikitext: {{Image
 * documentation|...}} IS the store-template that writes the Images row (in the
 * File namespace only). Param names are the template's lowercase forms; note
 * `license` maps to the Cargo `Licence` field, and latitude+longitude are
 * combined into Coordinates by the template.
 * ==========================================================================*/

// The page a logo belongs to, for subject=. One page, because Images.Subject
// is one: the first ride when several are named.
function logoOwner( s ) {
	const kind = typesOf( s )[ 0 ];
	const pageOf = function ( e ) { return ( e && ( e.page || e.name ) ) || ''; };
	if ( kind === 'company' ) { return pageOf( s.company ); }
	if ( kind === 'park' ) { return pageOf( s.park ); }
	if ( RIDE_KINDS[ kind ] ) { return pageOf( ridesOf( s )[ 0 ] ); }
	return '';
}

// Auto-categories: the park when known; else, for a park-less but IDENTIFIED
// attraction, the attraction's own category — the same "file it under its
// subject" rule one level down. Only a genuinely unidentified subject falls
// through to the unidentified bucket by type (and country, when given).
//
// A list, because that last branch can produce more than one: a photo holding
// both an unnamed coaster and an unnamed flat ride belongs in BOTH unidentified
// buckets. The earlier branches still yield one.
function autoCategories( s ) {
	if ( s.logo ) { return logoCategories( s ); }
	if ( s.park && ( s.park.page || s.park.name ) ) {
		return [ 'Category:' + ( s.park.page || s.park.name ) ];
	}
	const rides = ridesOf( s );
	if ( rides.length ) {
		const first = rides[ 0 ].page || rides[ 0 ].name;
		if ( first ) { return [ 'Category:' + first ]; }
	}
	return typesOf( s ).reduce( function ( out, t ) {
		const plural = TYPE_NOUNS_PLURAL[ t ];
		if ( !plural ) { return out; }
		let cat = 'Category:Pictures of unidentified ' + plural;
		if ( s.country ) { cat += ' in ' + s.country; }
		if ( out.indexOf( cat ) === -1 ) { out.push( cat ); }
		return out;
	}, [] );
}

// A logo goes in its kind's logo bucket, then under its subject the way a
// photo does: the park when there is one, else the ride. A company's logo gets
// the bucket alone, since a company category is rare and a guessed one would
// be a red link on most uploads.
function logoCategories( s ) {
	const kind = typesOf( s )[ 0 ];
	const out = [];
	if ( LOGO_CATEGORIES[ kind ] ) { out.push( LOGO_CATEGORIES[ kind ] ); }
	if ( kind !== 'park' && !RIDE_KINDS[ kind ] ) { return out; }
	const park = s.park && ( s.park.page || s.park.name );
	const ride = ridesOf( s )[ 0 ];
	const under = park || ( ride && ( ride.page || ride.name ) );
	if ( under ) { out.push( 'Category:' + under ); }
	return out;
}

/**
 * The four {{Image documentation}} params a subject determines.
 *
 * Split out of buildFilePageText because the file-page editor writes exactly
 * these four back onto an EXISTING page, and a second transcription of the
 * mapping is a second thing to keep in step. subjectFromParams is its inverse;
 * the harness round-trips the pair.
 *
 * @param {Object} s a wizard subject
 * @return {Object} { attraction, park, operator, type }
 */
function subjectParams( s ) {
	const subject = s || {};
	if ( subject.logo ) { return logoParams( subject ); }
	return {
		attraction: ridesOf( subject ).map( function ( r ) { return r.page || r.name; } ).filter( Boolean ).join( '#' ),
		park: ( subject.park && ( subject.park.page || subject.park.name ) ) || '',
		// The showman/owner of a travelling-era pick (a park-less former-name
		// stint), so photos can be grouped by stint and follow a ride's history
		// of owners.
		operator: subject.operator || '',
		// '#'-joined like `attraction` above: Images.Type is a list field, and the
		// two lists are NOT positionally paired — this says "these kinds appear in
		// this photo", not "attraction[i] is of kind[i]".
		//
		// extraTypes passes through labels the cascade has no button for (`Logo`,
		// which the backfill writes). They only arrive by reading an existing
		// page, and dropping one on save would delete a fact the editor never
		// offered to change.
		type: typesOf( subject )
			.map( function ( t ) { return TYPE_LABELS[ t ]; } )
			.filter( Boolean )
			.concat( subject.extraTypes || [] )
			.join( '#' )
	};
}

// A logo's params: subject= names whose it is, and an attraction's logo also
// records attraction= and park=, as the backfill writes them. A park's logo
// leaves park= empty: it is not a photo taken at the park. Only a logo carries
// `subject`, because the file-page editor writes back every key this returns
// and would blank the subject= on a page it never offered to change.
function logoParams( subject ) {
	const isRide = !!RIDE_KINDS[ typesOf( subject )[ 0 ] ];
	return {
		attraction: isRide ?
			ridesOf( subject ).map( function ( r ) { return r.page || r.name; } ).filter( Boolean ).join( '#' ) : '',
		park: isRide ? ( ( subject.park && ( subject.park.page || subject.park.name ) ) || '' ) : '',
		operator: isRide ? ( subject.operator || '' ) : '',
		subject: logoOwner( subject ),
		type: [ LOGO_TYPE ].concat( ( subject.extraTypes || [] ).filter( function ( t ) {
			return String( t ).toLowerCase() !== LOGO_TYPE.toLowerCase();
		} ) ).join( '#' )
	};
}

/**
 * A value made safe to sit inside a template parameter.
 *
 * `|` and `}}` end a param — or the whole template — early. A description is
 * free text, so a stray one truncates the param and, in the `}}` case, closes
 * {{Image documentation}} itself and takes the Cargo row with it.
 *
 * Only TOP-LEVEL occurrences are escaped. A pipe inside a wikilink or nested
 * template is syntax the parser handles, and it is common in exactly this param
 * (a description often holds piped links), so escaping those would break them.
 *
 * The escape is an HTML character reference rather than {{!}}: it renders as the
 * character typed and depends on no template existing. If the braces do not
 * balance, nothing can be trusted as structure, so everything is escaped.
 *
 * `=` needs no handling: add() writes the param name before the first one, so
 * any later `=` is already part of the value.
 *
 * @param {*} value
 * @return {string}
 */
const PARAM_ENTITIES = { '|': '&#124;', '{': '&#123;', '}': '&#125;' };

function escapeParamValue( value ) {
	const src = String( value == null ? '' : value );
	let out = '';
	let depth = 0;
	let link = 0;
	let i = 0;
	while ( i < src.length ) {
		const two = src.substr( i, 2 );
		if ( two === '{{' ) { depth++; out += two; i += 2; continue; }
		if ( two === '}}' ) {
			if ( depth > 0 ) { depth--; out += two; } else { out += '&#125;&#125;'; }
			i += 2;
			continue;
		}
		if ( two === '[[' ) { link++; out += two; i += 2; continue; }
		if ( two === ']]' ) {
			if ( link > 0 ) { link--; }
			out += two;
			i += 2;
			continue;
		}
		const c = src.charAt( i );
		out += ( c === '|' && depth === 0 && link === 0 ) ? PARAM_ENTITIES[ c ] : c;
		i++;
	}
	// An unclosed construct means the scan above was reading the wrong things as
	// structure. Fall back to escaping every metacharacter: the value renders as
	// typed, and cannot take the template with it.
	if ( depth > 0 ) {
		return src.replace( /[|{}]/g, function ( c ) { return PARAM_ENTITIES[ c ]; } );
	}
	return out;
}

/**
 * A coordinate formatted for {{Coord}}, or '' if it isn't one.
 *
 * Trimmed of the excess precision EXIF carries: a phone's GPS is good to a few
 * metres but reports fourteen decimal places, the last ten being the arithmetic
 * of converting stored degrees/minutes/seconds. Coord asks for honest precision
 * (0.0001° is already under 11 m), so six places is generous. Number() after
 * toFixed drops the padding, so a hand-typed "51.5" stays "51.5".
 *
 * Number() rather than parseFloat() to parse, because parseFloat("51°N") returns
 * 51 — a value typed in another notation is exactly what must not be silently
 * reinterpreted. Anything not a clean number yields '', suppressing the template
 * rather than emitting a broken one; latitude/longitude still carry it as given.
 *
 * @param {*} value
 * @param {number} limit 90 for a latitude, 180 for a longitude
 * @return {string}
 */
function formatCoord( value, limit ) {
	const s = String( value == null ? '' : value ).trim();
	const n = Number( s );
	if ( s === '' || !isFinite( n ) || Math.abs( n ) > limit ) { return ''; }
	return String( Number( n.toFixed( 6 ) ) );
}

function buildFilePageText( photo ) {
	const s = photo.subject || {};
	const d = photo.details || {};
	const src = photo.source || {};
	const exif = photo.exif || {};
	const gps = exif.gps || {};

	const params = subjectParams( s );
	const attraction = params.attraction;
	const park       = params.park;
	const operator   = params.operator;
	const type       = params.type;
	// A logo with no link given says nothing about its source, rather than
	// claiming one is unknown: its licence is settled either way.
	const source  = s.logo ? ( src.source || '' ) : ( src.source || 'unknown' );
	const author  = src.author  || '';
	const license = src.license || 'unsure';
	// Left out when the uploader wrote nothing: no generated caption.
	const description = d.description ? String( d.description ).trim() : '';

	const lines = [ '{{Image documentation' ];
	// Every value goes through escapeParamValue — including the ones that look
	// safe. A ride or park name is free text on a manual add, and "safe today"
	// is not a property worth relying on when the cost of being wrong is a
	// silently truncated param and a lost Cargo row.
	function add( k, v ) {
		if ( v !== undefined && v !== null && String( v ).trim() !== '' ) {
			lines.push( '|' + k + '=' + escapeParamValue( v ) );
		}
	}
	add( 'description', description );
	add( 'attraction', attraction );
	add( 'park', park );
	// (verify) template param name — the {{Image documentation}} operator= field
	// is Alex's to add; the wizard emits it here so a stint's owner is recorded.
	add( 'operator', operator );
	add( 'subject', params.subject );
	add( 'type', type );
	// Date, coordinates and heading all come off the camera, so they all resolve
	// the same way: the Details stage's answer when the photo has been through
	// it, the stashed EXIF when it hasn't.
	//
	// The distinction is `undefined` vs `null`, and it carries real weight.
	// detailsOf() writes null for a field the user emptied, so `null` means "the
	// contributor looked at this and said there isn't one" — a photo whose EXIF
	// position is wrong is corrected by clearing the box, and testing `!= null`
	// here would read that deliberate blank as "unset" and put the bad
	// coordinates straight back. `undefined` is the only honest "never asked".
	//
	// A logo has none of the three. Whatever metadata the file carries is from
	// whoever drew or exported it, so none of it is published.
	const fromExif = function ( value, fallback ) {
		if ( s.logo ) { return ''; }
		return value !== undefined ? value : ( fallback != null ? fallback : '' );
	};
	add( 'date', fromExif( d.date, exif.date ) );
	add( 'source', source );
	// The link the contributor gave. A card-backed source ({{Flickr|url}}) already
	// carries it; "Other / not listed" and "found, licence unsure" have no card,
	// so without this param their URL was required by the picker and then dropped.
	const url = String( src.url || '' ).trim();
	const inCard = ( src.cards || [] ).some( function ( c ) {
		return c.indexOf( url ) !== -1 || c.indexOf( url.replace( /=/g, '{{=}}' ) ) !== -1;
	} );
	if ( !inCard ) { add( 'url', url ); }
	add( 'author', author );
	add( 'license', license );
	// Coordinates are combined by the template — only emit as a complete pair.
	const lat = fromExif( d.lat, gps.lat );
	const lon = fromExif( d.lon, gps.lon );
	if ( String( lat == null ? '' : lat ).trim() !== '' && String( lon == null ? '' : lon ).trim() !== '' ) {
		add( 'latitude', lat );
		add( 'longitude', lon );
	}
	add( 'heading', fromExif( d.heading, exif.heading ) );
	lines.push( '}}' );

	let text = lines.join( '\n' );
	// The VISIBLE half of the coordinate. {{Image documentation}} renders no
	// location row of its own — latitude=/longitude= only feed the Cargo
	// Coordinates field — so a separate coordinate template puts the position and
	// its map link on the page, in the same place imported pages keep it.
	//
	// {{Coord}}, not the {{Location}} those pages use: the two are now one
	// template and there is no reason to point new pages at the redirect.
	//
	// Both halves or neither — Coord reads them positionally, so a lone latitude
	// would be parsed as a longitude.
	const coordLat = formatCoord( lat, 90 );
	const coordLon = formatCoord( lon, 180 );
	if ( coordLat && coordLon ) {
		text += '\n{{Coord|' + coordLat + '|' + coordLon + '}}';
	}
	// Notice-card templates ({{Flickr|url}}, {{CC-BY-SA}}, {{UnknownOrigin}}, …).
	if ( src.cards && src.cards.length ) {
		text += '\n' + src.cards.join( '\n' );
	}
	// The auto buckets — but only for a photo whose categories were never shown
	// to anyone. Once the Details stage has materialised them (marked by
	// `categoriesAuto`), the list below IS the answer, including the deliberate
	// absence of a category the user removed; recomputing here would put it
	// straight back and make the removal impossible.
	const cats = s.categoriesAuto === undefined ? autoCategories( s ) : [];
	cats.forEach( function ( cat ) { text += '\n[[' + cat + ']]'; } );
	// Manual categories (subject.categories) — the contributor's own picks, from
	// the Details stage for any photo and from the cascade for an "Other" one,
	// both writing this same list. Each is a bare category name; emit as a
	// Category link, skipping blanks and anything already emitted as an auto
	// bucket.
	( s.categories || [] ).forEach( function ( name ) {
		const clean = String( name == null ? '' : name ).replace( /^\s*category:\s*/i, '' ).trim();
		if ( !clean ) { return; }
		const full = 'Category:' + clean;
		if ( cats.indexOf( full ) === -1 && text.indexOf( '[[' + full + ']]' ) === -1 ) {
			text += '\n[[' + full + ']]';
		}
	} );
	return text;
}

/* ============================================================================
 * Editing a file page that already exists
 *
 * The wizard writes a File page once, from nothing. The file-page editor
 * (image-doc-editor.vue) is the other direction: read what a page says, let it
 * be corrected, write back only what changed. It exists because ~23k files
 * predate the wizard emitting attraction/park/type, and the bot backfill only
 * reaches the ones whose description parses — the rest need a human.
 *
 * Everything here composes: readParams/writeParams do the string work,
 * subjectFromParams/subjectParams do the meaning, these do the round-trip.
 * ==========================================================================*/

// Label → cascade type: the inverse of TYPE_LABELS, built from it so the two
// cannot drift. Matched case-insensitively because the param is hand-written on
// plenty of pages ("roller coaster", "Roller Coaster").
const TYPE_VALUES = Object.keys( TYPE_LABELS ).reduce( function ( map, value ) {
	map[ TYPE_LABELS[ value ].toLowerCase() ] = value;
	return map;
}, {} );

/**
 * A wizard subject reconstructed from {{Image documentation}} params.
 *
 * The inverse of subjectParams, with three things it cannot know:
 *
 *  • which KIND each named attraction is. The two params were never positionally
 *    paired, so every ride comes back `type: null`, which the cascade tolerates.
 *  • whether a missing attraction means "unidentified" or "not filled in yet".
 *    Assumes the latter, so the Save gate holds until a human answers; assuming
 *    the former would pass the completeness check on an unasserted fact.
 *  • whether a missing park means "travelling, no park" or "not filled in". Here
 *    it DOES assume the former, but only when the page names a ride: parkNone is
 *    the one state in which the ride step stays open, so without it the listed
 *    rides would be invisible and uneditable. The UI shows it as a selected
 *    answer, and picking a real park clears it.
 *
 * @param {Object} params from readParams
 * @param {string[]} [categories] the page's category names
 * @return {Object} a wizard subject
 */
function subjectFromParams( params, categories ) {
	const p = params || {};
	const types = [];
	const extraTypes = [];
	safe( p.type ).split( '#' ).forEach( function ( label ) {
		const clean = label.trim();
		if ( !clean ) { return; }
		const value = TYPE_VALUES[ clean.toLowerCase() ];
		if ( value ) {
			if ( types.indexOf( value ) === -1 ) { types.push( value ); }
		} else if ( extraTypes.indexOf( clean ) === -1 ) {
			// Preserved verbatim and written straight back out — see subjectParams.
			extraTypes.push( clean );
		}
	} );

	const rides = safe( p.attraction ).split( '#' )
		.map( function ( name ) { return name.trim(); } )
		.filter( Boolean )
		.map( function ( name ) { return { page: name, name: name, type: null }; } );

	const parkName = safe( p.park ).trim();
	const park = parkName ? { page: parkName, name: parkName } : null;

	return {
		types: types,
		type: types.length === 1 ? types[ 0 ] : null,
		extraTypes: extraTypes,
		park: park,
		parkUnknown: false,
		parkNone: !park && rides.length > 0,
		country: null,
		rides: rides,
		rideUnknown: false,
		operator: safe( p.operator ).trim() || null,
		categories: ( categories || [] ).slice()
	};
}

/**
 * Which of these categories have a page, so the picker can flag the ones that
 * don't — the signal the Blazor tagger drew as a red chip.
 *
 * A missing category is not an error (Coasterpedia's tree is nowhere near
 * exhaustive and committing a new one is a normal thing to do), so this only
 * ever colours the UI. Fails OPEN — an unreachable check reports everything as
 * existing rather than accusing every chip of being new.
 *
 * @param {string[]} names bare category names
 * @return {Promise<Object>} name → boolean
 */
function categoriesExist( names ) {
	const wanted = ( names || [] )
		.map( function ( n ) { return safe( n ).trim(); } )
		.filter( Boolean );
	if ( !wanted.length ) { return Promise.resolve( {} ); }
	// The titles cap is 50 per query for a normal user; chunk rather than
	// silently checking only the first 50 of a long list.
	const chunks = [];
	for ( let i = 0; i < wanted.length; i += 50 ) {
		chunks.push( wanted.slice( i, i + 50 ) );
	}
	return Promise.all( chunks.map( function ( chunk ) {
		return api.get( {
			action:        'query',
			titles:        chunk.map( function ( n ) { return 'Category:' + n; } ).join( '|' ),
			formatversion: 2
		} ).then( function ( res ) {
			return ( res && res.query && res.query.pages ) || [];
		} ).catch( function () {
			return chunk.map( function ( n ) { return { title: 'Category:' + n }; } );
		} );
	} ) ).then( function ( lists ) {
		const out = {};
		wanted.forEach( function ( n ) { out[ n ] = true; } );
		[].concat.apply( [], lists ).forEach( function ( pg ) {
			const name = String( pg.title || '' ).replace( /^[^:]+:/, '' );
			// Normalisation can rename a title on the way through (underscores,
			// first-letter case); map back onto the name we asked about.
			const key = wanted.indexOf( name ) !== -1 ? name : null;
			if ( key !== null ) { out[ key ] = !pg.missing; }
		} );
		return out;
	} );
}

/**
 * A file page's current wikitext and the timestamps an edit needs to detect
 * someone else having saved in the meantime.
 *
 * @param {string} title full page title, including the File: prefix
 * @return {Promise<Object>} { title, text, revid, baseTimestamp, startTimestamp, missing }
 */
function fetchFilePage( title ) {
	return api.get( {
		action:        'query',
		prop:          'revisions',
		titles:        title,
		rvprop:        'content|timestamp|ids',
		rvslots:       'main',
		curtimestamp:  true,
		formatversion: 2
	} ).then( function ( res ) {
		const page = ( ( ( res || {} ).query || {} ).pages || [] )[ 0 ] || {};
		const rev  = ( page.revisions || [] )[ 0 ] || {};
		const slot = ( rev.slots || {} ).main || {};
		return {
			title:          page.title || title,
			text:           slot.content || '',
			revid:          rev.revid || 0,
			baseTimestamp:  rev.timestamp || '',
			startTimestamp: ( res && res.curtimestamp ) || '',
			missing:        !!page.missing
		};
	} );
}

/**
 * A published file's own EXIF geo/date, read back off the wiki.
 *
 * The upload path reads this from the local file before stashing; there is no
 * local file here, so it comes from the image MediaWiki already parsed. It lets
 * the editor offer nearby parks exactly as the Upload stage does — on an old
 * photo with no park recorded, the camera's answer is the fastest way to it.
 *
 * Fails soft: no coordinates means no suggestions.
 *
 * @param {string} title full page title, including the File: prefix
 * @return {Promise<Object>} { gps, date, heading } — extractGeo's shape
 */
function fileGeo( title ) {
	return api.get( {
		action:        'query',
		prop:          'imageinfo',
		titles:        title,
		iiprop:        'metadata|commonmetadata',
		formatversion: 2
	} ).then( function ( res ) {
		const page = ( ( ( res || {} ).query || {} ).pages || [] )[ 0 ] || {};
		return extractGeo( ( page.imageinfo || [] )[ 0 ] );
	} ).catch( function () {
		return { gps: null, date: null, heading: null };
	} );
}

// The editor's own change tag, so a documentation fix is filterable in Recent
// changes separately from an upload. Gated on the same learned `allowedTags`
// set as the upload tags — an undefined tag name rejects the whole edit, so
// "not known" means send none. See uploadTags.
const TAG_DOCEDIT = 'imagewizard-docedit';

function docEditTags() {
	if ( !allowedTags || !allowedTags.size ) { return []; }
	return [ TAG_ALL, TAG_DOCEDIT ].filter( function ( t ) { return allowedTags.has( t ); } );
}

/**
 * Save an edited file page.
 *
 * Conflict-safe: basetimestamp is the revision the editor was seeded from, so a
 * save that lands after someone else's is refused by the API (`editconflict`)
 * rather than overwriting them. `nocreate` because this only ever edits a page
 * that already exists — if the title has moved out from under us, failing is
 * the right answer, not creating a stray page at the old name.
 *
 * @param {Object} page from fetchFilePage
 * @param {string} text the new wikitext
 * @param {string} summary edit summary
 * @return {Promise<Object>} the raw API result
 */
function saveFilePage( page, text, summary ) {
	const params = {
		action:         'edit',
		title:          page.title,
		text:           text,
		summary:        summary,
		basetimestamp:  page.baseTimestamp,
		starttimestamp: page.startTimestamp,
		nocreate:       true,
		assert:         'user',
		formatversion:  2
	};
	const tags = docEditTags();
	if ( tags.length ) { params.tags = tags.join( '|' ); }
	return api.postWithEditToken( params ).catch( function ( code ) {
		// Same defence as publishOnce: a tag the wiki has since stopped defining
		// must not cost someone their edit. Drop the tags and go again, once.
		if ( params.tags && TAG_REFUSED_CODES.indexOf( String( code ) ) !== -1 ) {
			allowedTags = null;
			delete params.tags;
			return api.postWithEditToken( params );
		}
		return Promise.reject( code );
	} );
}

/**
 * Rename a file, leaving a redirect behind.
 *
 * The redirect is not optional: every article, gallery and Cargo row still
 * naming the old title keeps resolving through it, and suppressing it would
 * break exactly the pages the file is used on. `movetalk` carries the file's
 * talk page along; `ignorewarnings` is deliberately NOT set, so a move onto an
 * existing title fails loudly.
 *
 * @param {string} from
 * @param {string} to
 * @param {string} reason
 * @return {Promise<Object>}
 */
function moveFile( from, to, reason ) {
	return api.postWithEditToken( {
		action:        'move',
		from:          from,
		to:            to,
		reason:        reason,
		movetalk:      true,
		assert:        'user',
		formatversion: 2
	} );
}

/**
 * The title this file WOULD get if it were uploaded through the wizard today,
 * or null when the name it already has is right.
 *
 * "Right" means it matches the stem with or without a sequence number, so
 * `Nemesis (Alton Towers) 2013 01` and `… 2013` both qualify and neither
 * prompts. Only a genuinely different stem — the subject was just corrected, or
 * the file predates the naming convention — is worth a suggestion.
 *
 * previewTitle allocates the next FREE number, so accepting one never collides.
 *
 * @param {Object} photo { subject, details }
 * @param {string} currentTitle the file's present name, no File: prefix, no extension
 * @return {Promise<string|null>}
 */
function suggestTitle( photo, currentTitle ) {
	const args = titleArgsFor( photo );
	// A subject that names neither a ride nor a park has no title to offer —
	// titleStem would fall back to "Unidentified photo", and proposing THAT as
	// a rename for a file already called "Sky Coaster, Wet'n'Wild (2026)" is
	// worse than saying nothing. The suggestion reappears the moment the
	// cascade identifies something, which is the point at which it is worth
	// having.
	if ( !args.name ) { return Promise.resolve( null ); }
	return titleStem( args ).then( function ( rawStem ) {
		const stem = fileSafeStem( rawStem );
		if ( !stem ) { return null; }
		const current = safe( currentTitle ).trim();
		// Anchored on the stem so "Nemesis (Alton Towers) 2013 01" matches but
		// "Nemesis (Alton Towers) 2013 entrance" does not.
		const escaped = stem.replace( /[.*+?^${}()|[\]\\]/g, '\\$&' );
		if ( new RegExp( '^' + escaped + '(?: \\d+)?$' ).test( current ) ) { return null; }
		return previewTitle( photo );
	} );
}

// Build allocation items for a batch: compute each stem (skipping photos with a
// user-edited title, which are used verbatim). Shared by preview and publish so
// the number shown in Details matches the one published.
function buildItems( photos ) {
	return photos.reduce( function ( chain, p ) {
		return chain.then( function ( items ) {
			if ( p.details && p.details.title ) {
				items.push( { photo: p, stem: null, ext: extForPhoto( p ) } );
				return items;
			}
			return stemFor( p ).then( function ( stem ) {
				items.push( { photo: p, stem: fileSafeStem( stem ), ext: extForPhoto( p ), keep: !!keptNameFor( p ) } );
				return items;
			} );
		} );
	}, Promise.resolve( [] ) );
}

// The de-conflicted title each photo WOULD publish under (stem + NN, no ext),
// keyed by id — for the editable Details field, so same-batch siblings show 01,
// 02, … rather than all 01.
function previewBatchTitles( photos ) {
	return buildItems( photos ).then( allocateTitles ).then( function ( alloc ) {
		const map = {};
		alloc.items.forEach( function ( it ) { map[ it.photo.id ] = it.filename.replace( /\.[^.]+$/, '' ); } );
		return map;
	} );
}

// Normalisation key for spotting two batch items that would land on the SAME File
// page: MediaWiki unifies spaces/underscores and upper-cases the first letter, so
// mirror just that much — enough to catch a hand-typed duplicate within a batch.
function titleKey( name ) {
	const s = String( name == null ? '' : name ).replace( /_/g, ' ' ).trim();
	return s.charAt( 0 ).toUpperCase() + s.slice( 1 );
}

// Which of these exact File titles already exist on-wiki (batched 50 at a time,
// normalised-title aware). Used to validate hand-typed titles at the Details gate;
// auto titles are de-conflicted by number instead and never need this. Fails soft:
// a failed query resolves to "none taken" so the gate never hard-blocks on a
// transient error — the publish-time collision guard is the backstop.
function existingFileTitles( titles ) {
	const uniq = [];
	titles.forEach( function ( t ) { if ( t && uniq.indexOf( t ) === -1 ) { uniq.push( t ); } } );
	const taken = {}; // normalised title -> true
	const norm  = {}; // requested title -> normalised
	function chunk( list ) {
		if ( !list.length ) { return Promise.resolve(); }
		const batch = list.slice( 0, 50 );
		return api.get( {
			action: 'query', prop: 'info', formatversion: 2, titles: batch.join( '|' )
		} ).then( function ( res ) {
			const q = ( res && res.query ) || {};
			( q.normalized || [] ).forEach( function ( n ) { norm[ n.from ] = n.to; } );
			( q.pages || [] ).forEach( function ( pg ) {
				if ( pg && !pg.missing && !pg.invalid ) { taken[ pg.title ] = true; }
			} );
			return chunk( list.slice( 50 ) );
		} );
	}
	return chunk( uniq )
		.then( function () {
			return function ( title ) { return taken[ norm[ title ] || title ] === true; };
		} )
		.catch( function () { return function () { return false; }; } );
}

// Resolve every photo to the exact title it will publish under, and surface any
// title a user must fix before we proceed — the Details gate. Auto titles are
// numbered against existing files AND in-batch siblings and never block. A
// hand-typed title blocks when it hits an existing file (same extension) or
// duplicates another photo in this batch: neither can be silently renumbered out
// from under the user's own choice. Resolves { allocations, conflicts }:
//   allocations[id] = { title, stem, ext, auto }   (title carries no extension)
//   conflicts       = [ { id, reason } ]            ('exists' | 'batch')
// The committed allocation is what publishBatch uploads — no re-scan at Finish —
// and `stem` rides along so a last-moment race can still bump to a free number.
function resolveBatch( photos ) {
	return buildItems( photos ).then( allocateTitles ).then( function ( alloc ) {
		const items = alloc.items;
		const manualTitles = items
			.filter( function ( it ) { return it.photo.details && it.photo.details.title; } )
			.map( function ( it ) { return 'File:' + it.filename; } );
		return existingFileTitles( manualTitles ).then( function ( existsOnWiki ) {
			// How many batch items would land on each normalised title.
			const counts = {};
			items.forEach( function ( it ) {
				const k = titleKey( it.filename );
				counts[ k ] = ( counts[ k ] || 0 ) + 1;
			} );
			const allocations = {};
			const conflicts = [];
			items.forEach( function ( it ) {
				const override = it.photo.details && it.photo.details.title;
				allocations[ it.photo.id ] = {
					title: it.filename.replace( /\.[^.]+$/, '' ),
					stem:  override ? fileSafeStem( override ) : it.stem,
					ext:   it.ext,
					auto:  !override
				};
				if ( !override ) { return; } // auto titles are never blocking
				if ( existsOnWiki( 'File:' + it.filename ) ) {
					conflicts.push( { id: it.photo.id, reason: 'exists' } );
				} else if ( counts[ titleKey( it.filename ) ] > 1 ) {
					conflicts.push( { id: it.photo.id, reason: 'batch' } );
				}
			} );
			return { allocations: allocations, conflicts: conflicts };
		} );
	} );
}

// Publish items straight from the allocation the Details gate committed onto each
// photo — no re-scan, no re-numbering: the title the user saw is the title we
// upload. `taken` is seeded from the committed auto numbers so a last-moment
// collision (someone grabbed the name in the gap) still bumps to a free number.
function itemsFromAllocations( photos ) {
	const items = [];
	const taken = {};
	photos.forEach( function ( p ) {
		const a = p.allocation || {};
		const ext = a.ext || extForPhoto( p );
		const title = a.title || String( p.name || 'File' ).replace( /\.[^.]+$/, '' );
		const stem = a.stem || null;
		items.push( { photo: p, stem: stem, ext: ext, filename: title + '.' + ext } );
		if ( stem ) {
			const m = String( title ).slice( stem.length + 1 ).match( /^(\d+)$/ );
			if ( m ) { ( taken[ stem ] || ( taken[ stem ] = {} ) )[ parseInt( m[ 1 ], 10 ) ] = true; }
		}
	} );
	return { items: items, taken: taken };
}

// 'exists-normalized' is only a true collision when the existing file shares our
// extension — a .jpg vs .jpeg twin is a different destination (UploadWizard's rule).
// Fails safe: if the warning value carries no parseable extension (e.g. MediaWiki
// hands back a non-string), assume same-extension so the caller reallocates rather
// than ignore-warnings overwriting a file we didn't create.
function sameExtNormalized( existing, ext ) {
	const m = String( existing || '' ).match( /\.([a-z0-9]+)$/i );
	return m ? m[ 1 ].toLowerCase() === String( ext ).toLowerCase() : true;
}

// Is a warning acceptable to publish through (ignorewarnings), given our ext?
//  • was-deleted            — our title was a previously deleted page; recreating
//                             it is exactly the intent (mirrors UploadWizard).
//  • exists-normalized of a DIFFERENT extension — a .jpeg twin of our .jpg isn't
//                             the same destination, so it's safe to proceed.
// A same-extension exists/exists-normalized is a real collision handled earlier
// (reallocated), never passed here.
function isAcceptablePublishWarning( key, warnings, ext ) {
	if ( key === 'was-deleted' ) { return true; }
	if ( key === 'exists-normalized' ) { return !sameExtNormalized( warnings[ key ], ext ); }
	return false;
}

// Human message for a blocking publish-warning set (collisions are auto-resolved
// upstream and don't reach here; these are the ones a user has to act on).
function describePublishWarnings( warnings ) {
	if ( warnings.duplicate ) { return 'A byte-identical file is already on the wiki.'; }
	if ( Object.prototype.hasOwnProperty.call( warnings, 'duplicate-archive' ) ) {
		return 'This file matches one that was deleted, so it won’t be uploaded again.';
	}
	if ( warnings.nochange ) { return 'That exact file already exists under this name.'; }
	if ( warnings.duplicateversions ) { return 'This matches an older version of the existing file.'; }
	// exists/page-exists reach here only for a user-chosen title (an auto-allocated
	// one is reallocated on collision instead) — nudge the user to rename it.
	if ( warnings.exists || warnings[ 'exists-normalized' ] || warnings[ 'page-exists' ] ) {
		return 'A file with this name already exists. Choose a different title.';
	}
	const keys = Object.keys( warnings );
	return 'Upload warning: ' + ( keys.join( ', ' ) || 'unknown' ) + '.';
}

/* Did a publish that *looked* failed actually land?
 *
 * The upload API intermittently reports a stash failure (stashedfilenotfound and
 * friends) for an upload the server nevertheless completed — UploadWizard hits the
 * same thing. Telling the user their photo failed when it is live on-wiki is the
 * worse error, so before surfacing any publish failure we ask the wiki directly.
 *
 * The check is deliberately strict, because a file at this title existing proves
 * nothing on its own — it could be somebody else's file we just collided with.
 * It counts as ours only if the current version is uploaded by this user AND is
 * newer than the moment this publish attempt began. Fails soft: an unanswerable
 * query is "not verified", so the original error stands.
 */
const VERIFY_SKEW_MS = 5 * 60 * 1000; // tolerate client/server clock disagreement

function verifyPublished( title, sinceMs ) {
	return api.get( {
		action:        'query',
		prop:          'imageinfo',
		iiprop:        'user|timestamp',
		formatversion: 2,
		titles:        'File:' + title
	} ).then( function ( res ) {
		const pg = ( ( res && res.query && res.query.pages ) || [] )[ 0 ];
		if ( !pg || pg.missing || pg.invalid ) { return false; }
		const ii = ( pg.imageinfo || [] )[ 0 ];
		if ( !ii ) { return false; }
		const me = window.mw && mw.config && mw.config.get( 'wgUserName' );
		if ( me && ii.user && ii.user !== me ) { return false; }
		const ts = Date.parse( ii.timestamp || '' );
		if ( sinceMs && ts && ts < sinceMs - VERIFY_SKEW_MS ) { return false; }
		return true;
	} ).catch( function () { return false; } );
}

/* ============================================================================
 * Change tags — what Recent changes can say about a wizard upload
 *
 * Three independent facets, applied to the upload log entry AND the File page
 * revision (action=upload's `tags` covers both):
 *
 *   imagewizard            every wizard upload, always
 *   imagewizard-file       bytes came from the user's own file picker    ┐ transport
 *   imagewizard-url        bytes were transferred from a URL (link/album)┘
 *   imagewizard-<source>   resolved provenance — flickr / commons / own / …
 *                          (names in SOURCE_TAGS, image-wizard-source.js)
 *   imagewizard-inplace    dropped straight onto an article rather than going
 *                          through the full wizard
 *
 * None implies another. "Found on Flickr" is a claim typed against a locally
 * picked file as often as it is a link we fetched, and a patroller checking
 * attribution wants both. In-place is an ENTRY POINT, not a transport. There is
 * no complementary `imagewizard-full` — its absence is that.
 *
 * GATED on what the wiki actually defines: `tags` is validated as an ENUM of
 * Special:Tags' defined tags, so one unknown name fails the whole request and
 * the photo does not publish. The wanted set is intersected with the wiki's live
 * list (learned on the entry gate's round-trip) and is empty when that list
 * could not be read — a missing tag costs a filter, a rejected upload costs the
 * user their photo. So the gadget is safe to deploy before the tags exist and
 * starts tagging once they do, with no second deploy.
 * ==========================================================================*/

// Manual (Special:Tags) tags this wiki will accept on a write, or null for "not
// known" — which means send none. Filled by checkUploadAccess, cleared if the
// wiki refuses a tag anyway (see publishOnce).
let allowedTags = null;

const TAG_ALL     = 'imagewizard';
const TAG_FILE    = 'imagewizard-file';
const TAG_URL     = 'imagewizard-url';
const TAG_INPLACE = 'imagewizard-inplace';

function uploadTags( photo ) {
	if ( !allowedTags || !allowedTags.size ) { return []; }
	const want = [ TAG_ALL ];
	// kind is the record's own transport marker, set where the bytes entered:
	// 'file' by the Upload stage's picker, 'url' by a single link or a Cull commit.
	// A picked file swapped for its full-size original on Source publishes
	// fetched bytes, so it is a URL transfer.
	// `ownBytes` is the other way round: a photo we looked up on its source, or
	// fetched a small copy of, publishing the uploader's own file.
	const fetched = !photo.ownBytes &&
		( photo.kind === 'url' || !!( photo.original && photo.original.state === 'used' ) );
	if ( ( photo.kind === 'file' || photo.ownBytes ) && !fetched ) { want.push( TAG_FILE ); }
	if ( fetched ) { want.push( TAG_URL ); }
	const src = sourceTagFor( ( photo.source || {} ).sourceId );
	if ( src ) { want.push( src ); }
	// Stamped per record by Main's entryStamp() — the wizard instance that knew
	// its own mode is long out of reach by the time a batch publishes.
	if ( photo.inplace ) { want.push( TAG_INPLACE ); }
	return want.filter( function ( t ) { return allowedTags.has( t ); } );
}

// How the API refuses a tag: `badvalue` is the `tags` enum rejecting a name the
// wiki doesn't define — `tags` is the only param on this request whose value we
// don't control outright, so badvalue on a tagged post is the tag list; the
// tags-apply-* codes are the permission check further in.
const TAG_REFUSED_CODES = [
	'badvalue', 'tags-apply-not-allowed-one', 'tags-apply-not-allowed-multi',
	'tags-apply-no-permission', 'tags-apply-blocked'
];

// One publish attempt (unstash into `title`). Resolves with the raw API result;
// ratelimited/badtoken retried transparently. ignorewarnings only when we've
// decided the surviving warnings are acceptable.
function publishOnce( photo, title, ignore ) {
	const tags = uploadTags( photo );
	function post( withTags ) {
		const params = {
			action:         'upload',
			filekey:        photo.filekey,
			filename:       title,
			text:           buildFilePageText( photo ),
			comment:        'Uploaded via image wizard',
			// `false`, never 0 — a MediaWiki boolean param is on whenever it is
			// PRESENT, whatever its value, so `ignorewarnings=0` ignores warnings.
			// mw.Api strips a false param; see stashFile.
			ignorewarnings: ignore ? 1 : false,
			// See stashFile — a session that lapses between stash and publish
			// surfaces as assertuserfailed rather than a vaguer permission code.
			assert:         'user'
		};
		if ( withTags && tags.length ) { params.tags = tags; }
		return apiCall( function () { return api.postWithEditToken( params ); } );
	}
	return withApiRetry( function () {
		if ( !tags.length ) { return post( false ); }
		return post( true ).catch( function ( err ) {
			// Only reachable if the live tag list changed under us mid-session (a tag
			// deleted at Special:Tags, a right revoked) — uploadTags has already
			// filtered to what the wiki said it accepts. Either way a tag must never
			// cost the user their photo: give up on tagging for the rest of the
			// session and publish untagged. The stash is untouched by a rejected
			// request, so the same filekey re-posts fine.
			if ( TAG_REFUSED_CODES.indexOf( String( err && err.code ) ) !== -1 ) {
				allowedTags = new Set();
				return post( false );
			}
			throw err;
		} );
	} );
}

/* Spam filter. SpamBlacklist refuses the whole page for one listed link, and the
 * list is Wikimedia's global one, which includes linktr.ee. The link is nearly
 * always in a credit or description the photographer wrote (Commons Attribution,
 * a Flickr real name), so it is dropped from those two fields and the photo
 * publishes with the name and words kept. A listed link in the source itself
 * can't be dropped; that row fails with a message saying so.
 *
 * A match is the listed entry as it hit, host plus the path's first character
 * ("linktr.ee/P"), so containment is the test.
 */
const SPAM_CODES = [ 'spamblacklist', 'spam-blacklisted-link', 'spamprotectiontext' ];
// Parens excluded, so a link wrapped in brackets leaves an empty pair to tidy away.
// No example URL of a listed site in this file: the spam filter checks the
// gadget page's own text too, and refuses the save.
const LINK_PATTERN = /(?:https?:)?\/\/[^\s|\[\]{}<>"()]+/gi;
const BRACKET_LINK_PATTERN = /\[((?:https?:)?\/\/[^\s\]]+)(?:\s+([^\]]*))?\]/gi;

function isSpamRefusal( err ) { return SPAM_CODES.indexOf( String( err && err.code ) ) !== -1; }

function spamMatchesOf( err ) {
	const r = err && err.result;
	const e = r && ( r.error || ( r.errors && r.errors[ 0 ] ) );
	const sb = e && ( e.spamblacklist || ( e.data && e.data.spamblacklist ) );
	const m = sb && ( sb.matches !== undefined ? sb.matches : sb );
	if ( Array.isArray( m ) ) { return m.map( String ); }
	return typeof m === 'string' && m ? m.split( '|' ) : [];
}

function isListedLink( url, matches ) {
	const u = String( url ).toLowerCase();
	return matches.some( function ( m ) {
		const needle = String( m ).toLowerCase().replace( /^(?:https?:)?\/\//, '' );
		return needle !== '' && u.indexOf( needle ) !== -1;
	} );
}

// Drop each listed link from free text: a [url label] keeps its label, a bare
// url goes, and the separator it leaves behind goes with it.
function withoutListedLinks( text, matches ) {
	const before = String( text || '' );
	const out = before
		.replace( BRACKET_LINK_PATTERN, function ( all, url, label ) {
			return isListedLink( url, matches ) ? ( label || '' ) : all;
		} )
		.replace( LINK_PATTERN, function ( url ) { return isListedLink( url, matches ) ? '' : url; } );
	if ( out === before ) { return before; }
	return out
		.replace( /\(\s*\)|\[\s*\]/g, '' )
		.replace( /\s+([,;:.])/g, '$1' )
		.replace( /([,;:|·–—-])(\s*[,;:|·–—-])+/g, '$1' )
		.replace( /[ \t]{2,}/g, ' ' )
		.replace( /^[\s,;:|·–—-]+|[\s,;:|·–—-]+$/g, '' );
}

// The listed sites, for the message: "linktr.ee/P" → "linktr.ee".
function listedSites( matches ) {
	const seen = [];
	matches.forEach( function ( m ) {
		const site = String( m ).replace( /^(?:https?:)?\/\//, '' ).split( '/' )[ 0 ];
		if ( site && seen.indexOf( site ) === -1 ) { seen.push( site ); }
	} );
	return seen.join( ', ' ) || 'a blocked site';
}

// The refusal sometimes arrives without its matches. Ask the filter about every
// link in the page text instead; it answers with the same match strings.
function spamMatchesFor( err, photo ) {
	const known = spamMatchesOf( err );
	if ( known.length ) { return Promise.resolve( known ); }
	const urls = urlsInText( buildFilePageText( photo ) );
	if ( !urls.length ) { return Promise.resolve( [] ); }
	return Promise.resolve( api.get( { action: 'spamblacklist', url: urls.join( '|' ) } ) ).then( function ( res ) {
		const sb = res && res.spamblacklist;
		return ( sb && sb.result === 'blacklisted' && sb.matches ) || [];
	}, function () { return []; } );
}

function urlsInText( text ) {
	return ( String( text || '' ).match( LINK_PATTERN ) || [] ).map( function ( u ) {
		return u.indexOf( '//' ) === 0 ? 'https:' + u : u;
	} );
}

// A copy of the photo with listed links gone from the credit and description,
// or null when neither held one.
function photoWithoutListedLinks( photo, matches ) {
	const src = photo.source || {};
	const d = photo.details || {};
	const author = withoutListedLinks( src.author, matches );
	const description = withoutListedLinks( d.description, matches );
	if ( author === String( src.author || '' ) && description === String( d.description || '' ) ) { return null; }
	return Object.assign( {}, photo, {
		source: Object.assign( {}, src, { author: author } ),
		details: Object.assign( {}, d, { description: description } )
	} );
}

function spamRefusalText( matches ) {
	if ( !matches.length ) {
		return 'The wiki’s spam filter blocked a link in this photo’s source or credit. ' +
			'Add the photo again without that link.';
	}
	const sites = listedSites( matches );
	return 'This photo can’t be published, because its source link points to ' + sites +
		' and the wiki blocks links to that site. Add the photo again with a link to the page the photo itself is on.';
}

// Lazily learn which NN a stem already uses on-wiki — once per stem — and fold it
// into the shared `taken` map. Triggered ONLY when a committed title actually
// collides at publish (a race, or a retry whose seeded map lacks already-published
// siblings): the happy path uploads the Details-resolved title with no scan. This
// keeps reallocation jumping straight to a free number instead of walking — and
// failed-upload-POSTing — through every taken one.
function ensureStemScanned( stem, taken, scanned ) {
	if ( !stem || scanned[ stem ] ) { return Promise.resolve(); }
	scanned[ stem ] = true;
	return existingTitlesFor( [ stem ] ).then( function ( map ) {
		const set = taken[ stem ] || ( taken[ stem ] = {} );
		Object.keys( map[ stem ] || {} ).forEach( function ( n ) { set[ n ] = true; } );
	} ).catch( function () {} );
}

// Publish one item, inspecting warnings instead of blanket-ignoring them:
//  • blacklisted title            → error (before any write)
//  • exists / exists-normalized   → title race; scan the stem's taken numbers,
//                                   reserve a fresh NN and retry (never overwrite
//                                   another user's file)
//  • only was-deleted             → recreate deliberately (retry ignoring)
//  • duplicate / duplicate-archive / nochange / duplicateversions / other
//                                 → error with an actionable message
// Never rejects — every outcome is a result row (kept retryable in Finish).
function publishItem( it, taken, scanned ) {
	// The title the Details gate committed. If a mid-flight collision forces a
	// reallocation, the result carries `renamedFrom` so Finish can flag the bump.
	const committed = it.filename;
	const startedAt = Date.now();
	// Set when the spam filter's listed links were dropped from the credit or
	// description, so Finish can say what was left out.
	let droppedSites = null;
	function publishedRow() {
		const row = { id: it.photo.id, status: 'published', title: it.filename, subject: it.photo.subject };
		if ( it.filename !== committed ) { row.renamedFrom = committed; }
		if ( droppedSites ) { row.droppedLinks = droppedSites; }
		return row;
	}
	// Last word on any would-be failure: if the file is live under our title after
	// all, report the success that actually happened rather than the error the API
	// claimed (see verifyPublished).
	function errorRow( message ) {
		return verifyPublished( it.filename, startedAt ).then( function ( live ) {
			return live ? publishedRow() : { id: it.photo.id, status: 'error', error: message };
		} );
	}
	function settleWarnings( warnings, keys ) {
		if ( keys.every( function ( k ) { return isAcceptablePublishWarning( k, warnings, it.ext ); } ) ) {
			return publishOnce( it.photo, it.filename, true ).then( publishedRow );
		}
		return { id: it.photo.id, status: 'error', error: describePublishWarnings( warnings ) };
	}
	return checkTitleBlacklist( 'File:' + it.filename ).then( function ( bl ) {
		if ( bl ) { return { id: it.photo.id, status: 'error', error: bl.message }; }
		let attempts = 0;
		function tryPublish() {
			return publishOnce( it.photo, it.filename, false ).then( function ( res ) {
				const up = ( res && res.upload ) || {};
				if ( up.result === 'Success' || up.imageinfo ) {
					return publishedRow();
				}
				const warnings = up.warnings || {};
				const keys = Object.keys( warnings );
				if ( !keys.length ) {
					return errorRow( 'Couldn’t publish this photo.' );
				}
				const collision = warnings.exists ||
					( warnings[ 'exists-normalized' ] && sameExtNormalized( warnings[ 'exists-normalized' ], it.ext ) );
				if ( collision && attempts < 8 && it.stem ) {
					attempts++;
					return ensureStemScanned( it.stem, taken, scanned ).then( function () {
						if ( reallocateTitle( it, taken ) ) { return tryPublish(); }
						return settleWarnings( warnings, keys );
					} );
				}
				return settleWarnings( warnings, keys );
			} );
		}
		// One pass without the listed links. `it.photo` is this batch's own
		// reference, so a later Retry rebuilds from the queue and strips again.
		function tryWithoutListedLinks( err ) {
			return spamMatchesFor( err, it.photo ).then( function ( matches ) {
				const cleaned = matches.length ? photoWithoutListedLinks( it.photo, matches ) : null;
				if ( !cleaned ) {
					return errorRow( spamRefusalText( matches ) );
				}
				it.photo = cleaned;
				droppedSites = listedSites( matches );
				return tryPublish();
			} );
		}
		return tryPublish().catch( function ( err ) {
			if ( isSpamRefusal( err ) && !droppedSites ) { return tryWithoutListedLinks( err ); }
			throw err;
		} );
	} ).catch( function ( err ) {
		if ( isSpamRefusal( err ) ) {
			const matches = spamMatchesOf( err );
			return errorRow( spamRefusalText( matches ) );
		}
		return errorRow( errText( err ) );
	} );
}

/* ============================================================================
 * Post-publish purge — the article pages the new photo appears on
 *
 * A photo reaches a ride or park page through a Cargo query, never a wikilink,
 * so nothing in MediaWiki's link tables ties the File page to the article.
 * Publishing therefore does not invalidate the article's parser cache, and the
 * photo stays invisible until something else edits or purges the page.
 *
 * The pages come off the edge just written — `attraction` and `park` — resolved
 * as buildFilePageText resolves them, so the purge set cannot drift from what
 * was stored. redirects=1 because the gallery matches PD._pageNameOrRedirect: a
 * photo tagged with a redirect surfaces on the TARGET, whose cache is the stale
 * one.
 *
 * ORDER MATTERS. Purging before the Images row lands re-caches the article
 * WITHOUT the photo and leaves nothing to invalidate it again — strictly worse
 * than never purging. So Cargo is polled until the rows are visible, and only
 * confirmed photos' pages are purged.
 *
 * Cargo writes that row inline in PageSaveComplete, not via the job queue (see
 * PUBLISH_CONCURRENCY), so it is normally there on the first poll. The polling
 * covers the case where the write was lost to a lock collision — a row still
 * missing afterwards is gone, not late, and awaitCargoRows repairs those.
 *
 * Best-effort and never surfaced: the photos are already live by now, so a
 * failed purge means a gallery lags, not that anything was lost.
 * ==========================================================================*/

const PURGE_CHUNK      = 50;   // action=purge titles cap for a non-apihighlimits user
const CARGO_POLL_TRIES = 6;
const CARGO_POLL_MS    = 1500;

// Titles per read. The list rides in the parse URL; the module takes up to 100.
const STORED_ROWS_CHUNK = 50;

// Which of these File pages Cargo has actually stored an Images row for. Read
// through Module:ImageSubjects, not action=cargoquery, which is refused to anyone
// without runcargoqueries: most uploaders. One failed chunk fails the lot, so a
// page is never "repaired" because a read broke.
function storedImageRows( fileTitles ) {
	const have = new Set();
	let chain = Promise.resolve();
	for ( let i = 0; i < fileTitles.length; i += STORED_ROWS_CHUNK ) {
		const chunk = fileTitles.slice( i, i + STORED_ROWS_CHUNK );
		chain = chain
			.then( function () { return callModule( 'storedImages', { titles: chunk.join( '#' ) } ); } )
			.then( function ( d ) { ( d.stored || [] ).forEach( function ( t ) { have.add( t ); } ); } );
	}
	return chain.then( function () { return have; } );
}

// Re-run Cargo storage for a File page whose row never landed.
//
// Cargo 3.9.3 stores from PageSaveComplete and nowhere else, so nothing short of
// another save re-runs it: action=purge does not, forcelinkupdate does not, and
// there is no job to wait on. A null edit DOES fire the hook — MediaWiki rtrims
// the appended newline back off in TextContent::normalizeLineEndings, so the
// content is unchanged, no revision is created and page history stays clean, but
// the hook still runs and Cargo rebuilds Images, _pageData and _fileData. This is
// the manual "add a blank line and save it again" repair, automated.
//
// Best-effort, like everything else on this path: a failure here means a gallery
// lags until someone edits the page, not that anything is lost.
function nudgeCargoStore( title ) {
	return apiCall( function () {
		return api.postWithEditToken( {
			action:        'edit',
			title:         title,
			appendtext:    '\n',
			summary:       'Refreshing the page’s data after an upload',
			nocreate:      true,
			assert:        'user',
			formatversion: 2
		} );
	} ).catch( function () {} );
}

// Poll until every File page has its row, or we run out of patience; then try to
// repair whatever is still missing, since at that point it is lost rather than
// late. Resolves to the subset that landed — the caller purges for those and no
// others, so a page we could not repair is left alone rather than cached empty.
function awaitCargoRows( fileTitles ) {
	const confirmed = new Set();
	function attempt( n ) {
		const missing = fileTitles.filter( function ( t ) { return !confirmed.has( t ); } );
		if ( !missing.length ) { return Promise.resolve(); }
		return storedImageRows( missing ).then( function ( have ) {
			have.forEach( function ( t ) { confirmed.add( t ); } );
			if ( confirmed.size === fileTitles.length || n >= CARGO_POLL_TRIES ) { return; }
			return sleep( CARGO_POLL_MS ).then( function () { return attempt( n + 1 ); } );
		} );
	}
	function repair() {
		const missing = fileTitles.filter( function ( t ) { return !confirmed.has( t ); } );
		if ( !missing.length ) { return Promise.resolve(); }
		// Strictly one at a time: parallel nudges would recreate the very lock
		// collision that lost these rows in the first place. Cargo's write is
		// synchronous within the save, so one re-check afterwards is enough.
		return runPool( missing, 1, nudgeCargoStore )
			.then( function () { return storedImageRows( missing ); } )
			.then( function ( have ) { have.forEach( function ( t ) { confirmed.add( t ); } ); } );
	}
	return attempt( 1 )
		.then( repair )
		.then( function () { return confirmed; }, function () { return confirmed; } );
}

// The article pages a photo of this subject renders on: every tagged ride, plus
// the park, plus a logo's company. Mirrors buildFilePageText's `attraction` /
// `park` / `subject` resolution.
function pagesForSubject( s ) {
	const out = [];
	ridesOf( s || {} ).forEach( function ( r ) {
		const p = r && ( r.page || r.name );
		if ( p ) { out.push( p ); }
	} );
	const park = s && s.park && ( s.park.page || s.park.name );
	if ( park ) { out.push( park ); }
	// A company's logo shows in the company's own infobox.
	const company = s && s.company && ( s.company.page || s.company.name );
	if ( company ) { out.push( company ); }
	return out;
}

function purgeTitles( titles ) {
	const uniq = Array.from( new Set( titles.filter( Boolean ) ) );
	if ( !uniq.length ) { return Promise.resolve(); }
	const chunks = [];
	for ( let i = 0; i < uniq.length; i += PURGE_CHUNK ) {
		chunks.push( uniq.slice( i, i + PURGE_CHUNK ) );
	}
	// action=purge is POST-only (MW 1.29+) and needs no token. Failures are
	// swallowed per chunk so one bad batch can't strand the rest.
	// forcelinkupdate: PageImages records the page's photo at link update, not on
	// a plain purge, so without it page previews, search and the browser's
	// thumbnails miss the new lead photo until the page is next edited.
	return runPool( chunks, 2, function ( chunk ) {
		return apiCall( function () {
			return api.post( {
				action:          'purge',
				titles:          chunk.join( '|' ),
				redirects:       1,
				forcelinkupdate: 1,
				formatversion:   2
			} );
		} ).catch( function () {} );
	} );
}

/**
 * Refresh the galleries for a finished publish run. Takes publishBatch's result
 * rows; ignores everything that isn't a live 'published'. Never rejects.
 * @returns {Promise<string[]>} the article titles actually purged
 */
function refreshAfterPublish( results ) {
	const published = ( results || [] ).filter( function ( r ) {
		return r && r.status === 'published' && r.title;
	} );
	if ( !published.length ) { return Promise.resolve( [] ); }

	// Key by the title Cargo will have stored, not the one we uploaded: MediaWiki
	// normalises underscores to spaces and upper-cases the first letter, and a
	// user-edited title in Details can carry either. Without this the poll looks
	// for a row that exists under a different spelling and times out.
	function storedTitle( title ) {
		const t = String( title ).replace( /_/g, ' ' ).trim();
		return 'File:' + t.charAt( 0 ).toUpperCase() + t.slice( 1 );
	}

	const pagesByFile = new Map();
	published.forEach( function ( r ) {
		pagesByFile.set( storedTitle( r.title ), pagesForSubject( r.subject ) );
	} );

	return awaitCargoRows( Array.from( pagesByFile.keys() ) ).then( function ( confirmed ) {
		const pages = [];
		confirmed.forEach( function ( file ) {
			( pagesByFile.get( file ) || [] ).forEach( function ( p ) { pages.push( p ); } );
		} );
		return purgeTitles( pages ).then( function () {
			return Array.from( new Set( pages ) );
		} );
	} ).catch( function () { return []; } );
}

// Finish orchestration: unstash each committed title with up to CONCURRENCY
// publishes in flight at once. Titles were resolved and de-conflicted at the
// Details gate (resolveBatch) and ride on each photo's `allocation`, so there's
// no scan here — publishItem only reserves a fresh number (against the seeded
// `taken` map) on the rare mid-flight collision. As a fallback for any photo that
// reached Finish without an allocation, we allocate the old way. onProgress
// (done, total, result) fires as each settles; results are in item order.
function publishBatch( photos, onProgress, options ) {
	onProgress = onProgress || function () {};
	const limit = ( options && options.concurrency ) || PUBLISH_CONCURRENCY;
	const haveAlloc = photos.length && photos.every( function ( p ) {
		return p.allocation && p.allocation.title;
	} );
	const prep = haveAlloc ?
		Promise.resolve( itemsFromAllocations( photos ) ) :
		buildItems( photos ).then( allocateTitles );
	return prep
		.then( function ( alloc ) {
			const items = alloc.items;
			const taken = alloc.taken;
			const scanned = {}; // stems already scanned for taken NN (collision path)
			const total = items.length;
			let done = 0;
			return runPool( items, limit, function ( it ) {
				function record( r ) { done++; onProgress( done, total, r ); return r; }
				if ( !it.photo.filekey ) {
					return record( { id: it.photo.id, status: 'skipped', reason: 'never stashed (no filekey)' } );
				}
				return publishItem( it, taken, scanned ).then( record );
			} ).then( function ( results ) {
				// Deliberately NOT awaited: the photos are live and Finish should
				// render its result list now. The galleries catch up a few seconds
				// later, once Cargo has the rows (see refreshAfterPublish).
				refreshAfterPublish( results );
				return results;
			} );
		} );
}

module.exports = {
	// one API call, and one with its retries (image-wizard-flickr.js)
	apiCall,
	withApiRetry,
	// batch concurrency
	runPool,
	CONCURRENCY,
	FETCH_CONCURRENCY,
	MAX_QUEUE,
	// entry gate (asked once, at mount, before anything droppable renders)
	checkUploadAccess,
	// reads (Module:ImageSubjects)
	findNearbyParks,
	getRidesForPark,
	searchAttractions,
	getInstallations,
	searchParks,
	searchCategories,
	searchPages,
	categoriesExist,
	pageExists,
	findDisambiguations,
	getCountries,
	titleStem,
	renderWikitext,
	// pre-flight validation (before stash)
	validateUpload,
	// stash (Upload step)
	stashFile,
	stashImageInfo,
	stashThumbUrls,
	makeThumbDataUrl,
	extractGeo,
	// remote bytes (URL/album — /imagefetch)
	fetchRemote,
	sameRemoteUrl,
	// handover (?iw-url= from another site)
	readHandover,
	withoutHandover,
	clearHandover,
	handoverQuery,
	handoverRefusal,
	extFromFilename,
	exifFromMetadata,
	imageSizeOf,
	compareToOriginal,
	buildFetchedSource,
	// publish (Finish)
	previewTitle,
	previewBatchTitles,
	resolveBatch,
	publishBatch,
	// editing a file page that already exists (image-doc-editor.vue)
	escapeParamValue,
	subjectParams,
	subjectFromParams,
	autoCategories,
	suggestTitle,
	fetchFilePage,
	fileGeo,
	saveFilePage,
	moveFile,
	// post-publish gallery refresh (called by publishBatch; exported for retries)
	refreshAfterPublish,
	// raw purge — for a caller that knows a page is stale for its own reasons
	// (the in-place dialog purges the article it was opened over before it
	// reloads onto it, whatever the photos' subject turned out to be)
	purgeTitles
};
