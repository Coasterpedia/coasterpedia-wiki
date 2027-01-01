/**
 * image-wizard-licences.js
 *
 * Single source of truth for the "own work" CC licence presets and the helpers
 * that turn a selection (a preset id, or 'custom' + a hand-typed template) into
 * the notice-card wikitext, the Cargo `Licence` slug, and a human label. Shared by
 * the licence picker (renders the options) and the Source stage (builds the
 * file-page cards for both the batch and per-photo licence modes), so the
 * definitions live in exactly one place.
 */

// Keyed by the licence slug, which is also the value stored in the Cargo
// `Licence` field (lowercase Commons form, e.g. `cc-by-sa-4.0`) so consumers can
// tell the exact licence apart — the same values the /imagefetch backend stores.
const LICENCE_MAP = {
	'cc0':          { card: '{{CC0}}',               label: 'CC0 (public domain)' },
	'cc-by-4.0':    { card: '{{CC-BY|type=4.0}}',    label: 'CC BY 4.0' },
	'cc-by-3.0':    { card: '{{CC-BY|type=3.0}}',    label: 'CC BY 3.0' },
	'cc-by-sa-4.0': { card: '{{CC-BY-SA|type=4.0}}', label: 'CC BY-SA 4.0' },
	'cc-by-sa-3.0': { card: '{{CC-BY-SA|type=3.0}}', label: 'CC BY-SA 3.0' },
	'cc-by-sa-2.0': { card: '{{CC-BY-SA|type=2.0}}', label: 'CC BY-SA 2.0' },
	// PA-Community: {{PA-Community}} states 3.0 Unported.
	'cc-by-nc-nd-3.0': { card: '{{CC-BY-NC-ND|type=3.0}}', label: 'CC BY-NC-ND 3.0' },
	// Pexels' own licence, not CC0: free to use, but no selling unaltered copies
	// and no redistributing on another stock site. {{Pexels}} states it, so no card.
	'pexels':       { card: '',                       label: 'Pexels License' }
};

// The presets offered under "I took this myself" (order matters — first is the
// default). Everything else in the map is reachable via a found-source mapping.
const MINE_LICENCES = [ 'cc-by-sa-4.0', 'cc-by-4.0', 'cc0' ];

// The notice-card wikitext for a selection ('' when a custom template is blank).
function cardFor( licenceId, customLicence ) {
	if ( licenceId === 'custom' ) { return ( customLicence || '' ).trim(); }
	return ( LICENCE_MAP[ licenceId ] || {} ).card || '';
}

// The value stored in the Cargo `Licence` field: the slug itself.
function shortFor( licenceId ) {
	if ( licenceId === 'custom' ) { return 'custom'; }
	return LICENCE_MAP[ licenceId ] ? licenceId : '';
}

// A human-readable label for the note line.
function labelFor( licenceId, customLicence ) {
	if ( licenceId === 'custom' ) { return ( customLicence || '' ).trim() || 'a custom licence'; }
	return ( LICENCE_MAP[ licenceId ] || {} ).label || '';
}

// A readable name for any Cargo slug, including the ones a fetch reports that
// the presets don't offer: 'cc-by-nc-sa-2.0' → 'CC BY-NC-SA 2.0'.
function slugLabel( slug ) {
	const s = String( slug || '' );
	if ( LICENCE_MAP[ s ] ) { return LICENCE_MAP[ s ].label; }
	const cc = s.match( /^cc-([a-z-]+?)-(\d\.\d)(-[a-z]+)?$/ );
	if ( cc ) { return 'CC ' + cc[ 1 ].toUpperCase() + ' ' + cc[ 2 ] + ( cc[ 3 ] ? ' ' + cc[ 3 ].slice( 1 ).toUpperCase() : '' ); }
	if ( /^pd/.test( s ) ) { return 'Public domain'; }
	return s;
}

// Whether a selection is complete enough to publish (custom needs a template).
function isComplete( licenceId, customLicence ) {
	if ( licenceId === 'custom' ) { return ( customLicence || '' ).trim() !== ''; }
	return !!LICENCE_MAP[ licenceId ];
}

// Example templates shown to users. Kept as data (not inline in templates)
// because a literal "{{…}}" written inside a Vue mustache breaks the template
// compiler — it closes the interpolation at the first "}}".
const EG_TEMPLATE = '{{Cc-by-2.0}}';
const EG_PDSELF = '{{PD-self}}';

module.exports = { LICENCE_MAP, MINE_LICENCES, cardFor, shortFor, labelFor, slugLabel, isComplete, EG_TEMPLATE, EG_PDSELF };
