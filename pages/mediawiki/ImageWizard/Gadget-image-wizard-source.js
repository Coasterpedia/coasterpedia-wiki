/**
 * image-wizard-source.js
 *
 * Single source of truth for "where is this from" — the found-source catalogue
 * plus the pure helpers that turn one item's *selection* (branch + fields) into
 * a resolved source object, decide whether it's complete, and say which per-item
 * fields it needs. Shared by the source picker (renders the choices) and the
 * Source stage (builds the file-page source for the batch and per-photo modes),
 * so the rules live in exactly one place.
 *
 * A selection is plain data:
 *   { branch:'mine'|'found'|'unsure'|'logo'|null,
 *     licenceId, customLicence,                 // mine
 *     foundMode:'known'|'unsure-lic', sourceId, // found
 *     author, url, foundLicence }               // found (per item); url for a logo
 */

const { LICENCE_MAP, cardFor, shortFor, isComplete } = require( './image-wizard-licences.js' );

// tier: direct (fetch nudge) | link (link-only free) | other.
// geograph-de fetches only because geo.hlipp.de granted us an API key (Oct 2026);
// it blocks the server otherwise. If the key is withdrawn, drop back to `link` —
// never find another way in.
// `lookup`: each photo has its own licence, so it is read from the photo's link
// through /imagefetch (the Source stage does the fetch). Until 2026-10-27 these
// two published as CC BY-SA 4.0 without asking, which mislabelled NC photos.
// YouTube joined them in January 2027, after stills from standard-licence videos
// went up as CC BY.
// `video`: the link is to a video and the picture is a still from it, so there
// is never an image to fetch. `name`: the site, where the label says more.
// `smallOnly`: the source won't send us its full-size photos (image-wizard-flickr.js).
const SOURCES = {
	flickr:          { label: 'Flickr',               tier: 'direct',  card: 'Flickr',                         cardUrl: true,  licence: null,           licenceFixed: false, needsAuthor: true, lookup: true, smallOnly: true },
	geograph:        { label: 'Geograph',             tier: 'direct',  card: 'Geograph',                       cardUrl: true,  licence: 'cc-by-sa-2.0', licenceFixed: true,  needsAuthor: true },
	'geograph-de':   { label: 'Geograph Deutschland', tier: 'direct',  card: 'Geograph Deutschland',           cardUrl: true,  licence: 'cc-by-sa-2.0', licenceFixed: true,  needsAuthor: true },
	commons:         { label: 'Wikimedia Commons',    tier: 'direct',  card: 'Wikimedia Commons',              cardUrl: true,  licence: null,           licenceFixed: false, needsAuthor: true, lookup: true },
	'pa-community':  { label: 'PA-Community',         tier: 'link',    card: 'PA-Community',                   cardUrl: true,  licence: 'cc-by-nc-nd-3.0', licenceFixed: true, needsAuthor: false },
	pexels:          { label: 'Pexels',               tier: 'link',    card: 'Pexels',                         cardUrl: true,  licence: 'pexels',       licenceFixed: true,  needsAuthor: false },
	pxhere:          { label: 'Pxhere',               tier: 'link',    card: 'Pxhere',                         cardUrl: true,  licence: 'cc0',          licenceFixed: true,  needsAuthor: false },
	wikimapia:       { label: 'Wikimapia',            tier: 'link',    card: 'Wikimapia',                      cardUrl: true,  licence: 'cc-by-sa-3.0', licenceFixed: true,  needsAuthor: false },
	youtube:         { label: 'YouTube (CC BY)',      tier: 'link',    card: 'YouTube image creative commons', cardUrl: true,  licence: null,           licenceFixed: false, needsAuthor: true, lookup: true, video: true, name: 'YouTube' },
	other:           { label: 'Other / not listed',   tier: 'other',   card: null,                             cardUrl: false, licence: null,           licenceFixed: false, needsAuthor: true, custom: true }
};
function id( k ) { return { id: k, label: SOURCES[ k ].label }; }

/* ── Change tags (Special:Tags) ───────────────────────────────────────────────
 * The provenance half of an upload's change tags — see uploadTags() in
 * image-wizard-api.js for the transport half and the applied-at-publish gate.
 *
 * Keyed by resolved source id rather than derived from it: 'pa-community' is
 * tagged `imagewizard-pa`, so the mapping has to be spelled out. All lowercase,
 * because a change tag name is stored and matched VERBATIM — `Imagewizard-file`
 * would be a second, separate tag that nobody has defined.
 */
const SOURCE_TAGS = {
	own:            'imagewizard-own',
	unknown:        'imagewizard-unknown',
	flickr:         'imagewizard-flickr',
	commons:        'imagewizard-commons',
	geograph:       'imagewizard-geograph',
	'geograph-de':  'imagewizard-geograph-de',
	wikimapia:      'imagewizard-wikimapia',
	'pa-community': 'imagewizard-pa',
	pexels:         'imagewizard-pexels',
	pxhere:         'imagewizard-pxhere',
	youtube:        'imagewizard-youtube',
	other:          'imagewizard-other',
	logo:           'imagewizard-logo'
};

function sourceTagFor( sourceId ) { return SOURCE_TAGS[ sourceId ] || null; }

/* The /imagefetch backend reports a fetched photo's provenance as a LABEL
 * ('Flickr', 'Wikimedia Commons'), never an id — it owns that resolution and we
 * derive nothing from the URL (see buildFetchedSource). So a fetched source has
 * to be mapped back onto this catalogue before it can be tagged. Matched
 * case-insensitively against both the picker label and the notice-card name,
 * since the backend speaks the card vocabulary as well.
 *
 * An unrecognised label yields null: the upload still gets `imagewizard` and its
 * transport tag, just no provenance tag. Better a missing tag than a wrong one.
 */
const LABEL_TO_ID = ( function () {
	const out = {};
	function put( text, key ) {
		if ( text ) { out[ String( text ).trim().toLowerCase() ] = key; }
	}
	Object.keys( SOURCES ).forEach( function ( key ) {
		put( SOURCES[ key ].label, key );
		put( SOURCES[ key ].card, key );
	} );
	put( 'commons', 'commons' );   // the short form of 'Wikimedia Commons'
	put( 'youtube', 'youtube' );   // the label carries a ' (CC BY)' suffix
	put( 'own work', 'own' );      // the sentinels buildSource itself emits
	put( 'unknown', 'unknown' );
	return out;
}() );

function sourceIdFromLabel( label ) {
	return LABEL_TO_ID[ String( label || '' ).trim().toLowerCase() ] || null;
}

const SOURCE_GROUPS = [
	{ label: 'We can fetch these for you', items: [ id( 'flickr' ), id( 'geograph' ), id( 'geograph-de' ), id( 'commons' ) ] },
	{ label: 'Free to use with a link', items: [ id( 'pa-community' ), id( 'pexels' ), id( 'pxhere' ), id( 'wikimapia' ) ] },
	{ label: 'Video', items: [ id( 'youtube' ) ] },
	{ label: 'Other', items: [ id( 'other' ) ] }
];

function foundModeOf( sel ) { return ( sel && sel.foundMode ) || 'known'; }

// Escape a value going into a template parameter. A bare "=" (e.g. YouTube's
// "?v=…") would otherwise be read as a named-parameter separator, so swap it for
// the {{=}} magic word that renders a literal equals.
function escapeParam( value ) { return String( value || '' ).replace( /=/g, '{{=}}' ); }

// The chosen found-source config, or null (not in a known-found state).
function sourceCfg( sel ) {
	sel = sel || {};
	return ( sel.branch === 'found' && foundModeOf( sel ) === 'known' && sel.sourceId ) ? SOURCES[ sel.sourceId ] : null;
}

// Which per-item fields this selection needs.
function fieldsFor( sel ) {
	sel = sel || {};
	if ( sel.branch === 'logo' ) { return { author: false, url: true, licence: false }; }
	if ( sel.branch !== 'found' ) { return { author: false, url: false, licence: false }; }
	if ( foundModeOf( sel ) === 'unsure-lic' ) { return { author: false, url: true, licence: false }; }
	const cfg = SOURCES[ sel.sourceId ];
	if ( !cfg ) { return { author: false, url: false, licence: false }; }
	return { author: !!cfg.needsAuthor, url: true, licence: !!cfg.custom };
}

// The resolved source object for one item, or null when nothing usable yet.
// `sourceId` is the canonical catalogue key for what the user declared — carried
// alongside the human `source` label so the change tag (and anything else that
// needs to branch on provenance) reads an id instead of matching prose.
// The picker-relevant half of a selection, carried on the built source so that
// re-entering the Source stage can restore the answer instead of starting blank.
// Deliberately not the whole selection: author/url/foundLicence are per photo
// and already live on the photo's own selection.
function selOf( sel ) {
	sel = sel || {};
	return {
		branch: sel.branch || null,
		foundMode: sel.foundMode || null,
		sourceId: sel.sourceId || null,
		licenceId: sel.licenceId || null,
		customLicence: sel.customLicence || '',
		credit: sel.credit || '',
		author: sel.author || '',
		url: sel.url || '',
		foundLicence: sel.foundLicence || '',
		fetched: sel.fetched || null
	};
}

// What /imagefetch said about the photo's link, or null when there is no
// answer for the link as it stands now. An answer for an older link is stale.
function lookupFor( sel ) {
	const f = sel && sel.fetched;
	return f && f.url === String( sel.url || '' ).trim() ? f : null;
}

// Whether the photo's licence still has to be read from its link.
function needsLookup( sel ) {
	const cfg = sourceCfg( sel );
	return !!( cfg && cfg.lookup && /^https?:\/\/\S+$/i.test( String( sel.url || '' ).trim() ) && !lookupFor( sel ) );
}

/**
 * An own-work credit: the uploader's account linked to their user page, labelled
 * with whatever name they publish under.
 *
 * The piped form is what ~2,000 existing files already carry, and it is the one
 * that survives the read back: Module:CargoUtils.cleanName strips `[[A|B]]` to
 * `B` for the gallery and lightbox, where an unpiped `[[User:Alex]]` would show
 * as "User:Alex". The label therefore carries no wikilink metacharacters of its
 * own — a typed `|` would otherwise split it.
 *
 * An empty credit means "my account name", so clearing the box still credits
 * someone; no account at all (impossible for an upload, but not for a caller)
 * degrades to plain text rather than an empty link.
 *
 * @param {string} account the uploader's username
 * @param {string} credit the name to show, blank for the username
 * @return {string} wikitext for the `author` param
 */
function ownCredit( account, credit ) {
	const user = String( account == null ? '' : account ).trim();
	const shown = String( credit == null ? '' : credit ).replace( /[[\]|{}]/g, '' ).trim() || user;
	if ( !user || !shown ) { return shown; }
	return '[[User:' + user + '|' + shown + ']]';
}

function buildSource( sel, currentUser ) {
	sel = sel || {};
	if ( sel.branch === 'mine' ) {
		const card = cardFor( sel.licenceId, sel.customLicence );
		return { kind: 'mine', sourceId: 'own', source: 'Own work', author: ownCredit( currentUser, sel.credit ), license: shortFor( sel.licenceId ), cards: card ? [ card ] : [], bypass: false, sel: selOf( sel ) };
	}
	// A logo's licence is never the uploader's to choose: it belongs to whoever
	// owns the mark, and the wiki uses it under {{Copyright logo}}. The link goes
	// in source=, where the 955 logos uploaded before the wizard keep it. It is
	// optional, so an empty one writes no source at all rather than "unknown".
	if ( sel.branch === 'logo' ) {
		return { kind: 'logo', sourceId: 'logo', source: String( sel.url || '' ).trim(), author: '', license: 'copyright-logo', cards: [ '{{Copyright logo}}' ], bypass: false, sel: selOf( sel ) };
	}
	if ( sel.branch === 'unsure' ) {
		return { kind: 'unsure', sourceId: 'unknown', source: 'unknown', author: '', license: 'unsure', cards: [ '{{UnknownOrigin}}' ], bypass: true, sel: selOf( sel ) };
	}
	if ( sel.branch === 'found' ) {
		// "Found it, but I can't tell you the licence" is provenance-unknown for
		// tagging purposes too — a patroller triages it exactly like the unsure
		// branch, whatever URL came with it.
		if ( foundModeOf( sel ) === 'unsure-lic' ) {
			return { kind: 'found-unsure', sourceId: 'unknown', source: 'unknown', author: '', license: 'unsure', url: sel.url || '', cards: [ '{{UnknownOrigin}}' ], bypass: true, sel: selOf( sel ) };
		}
		const cfg = SOURCES[ sel.sourceId ];
		if ( !cfg ) { return null; }
		if ( cfg.lookup ) {
			// The backend's cards are the ones a pasted link would have written.
			const f = lookupFor( sel );
			if ( !f ) { return null; }
			return { kind: 'found', sourceId: sel.sourceId, source: cfg.label, author: sel.author || f.author || '', license: f.license, url: f.sourceUrl || sel.url || '', cards: ( f.cards || [] ).slice(), sel: selOf( sel ) };
		}
		const cards = [];
		if ( cfg.custom ) {
			const custom = ( sel.foundLicence || '' ).trim();
			if ( custom ) { cards.push( custom ); }
			return { kind: 'found', sourceId: sel.sourceId, source: cfg.label, author: sel.author || '', license: 'custom', url: sel.url || '', cards: cards, sel: selOf( sel ) };
		}
		const licDef = LICENCE_MAP[ cfg.licence ] || {};
		if ( cfg.card ) { cards.push( '{{' + cfg.card + ( cfg.cardUrl && sel.url ? '|' + escapeParam( sel.url ) : '' ) + '}}' ); }
		if ( ( !cfg.licenceFixed ) && licDef.card ) { cards.push( licDef.card ); }
		return { kind: 'found', sourceId: sel.sourceId, source: cfg.label, author: sel.author || '', license: shortFor( cfg.licence ), url: sel.url || '', cards: cards, sel: selOf( sel ) };
	}
	return null;
}

// Whether a selection has everything it needs to publish.
function isSelectionComplete( sel ) {
	sel = sel || {};
	if ( !sel.branch ) { return false; }
	if ( sel.branch === 'mine' ) { return isComplete( sel.licenceId, sel.customLicence ); }
	if ( sel.branch === 'unsure' || sel.branch === 'logo' ) { return true; }
	// found
	if ( foundModeOf( sel ) === 'unsure-lic' ) { return ( sel.url || '' ).trim() !== ''; }
	const cfg = SOURCES[ sel.sourceId ];
	if ( !cfg ) { return false; }
	if ( cfg.needsAuthor && !( sel.author || '' ).trim() ) { return false; }
	if ( cfg.custom && !( sel.foundLicence || '' ).trim() ) { return false; }
	if ( cfg.lookup && !lookupFor( sel ) ) { return false; }
	return ( sel.url || '' ).trim() !== '';
}

module.exports = { SOURCES, SOURCE_GROUPS, SOURCE_TAGS, foundModeOf, sourceCfg, fieldsFor, buildSource, selOf, isSelectionComplete, sourceTagFor, sourceIdFromLabel, lookupFor, needsLookup };
