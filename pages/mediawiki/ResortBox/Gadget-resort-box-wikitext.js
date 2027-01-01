/**
 * resort-box-wikitext.js — Gadget:ResortBoxDialog (hidden)
 *
 * The text side of the resort box: reading a wrapper template such as
 * {{Alton Towers Resort}}, writing one, and adding or removing the box on a
 * park page. No API calls, so the harness runs it under node.
 *
 * A wrapper is one {{Resort side box}} call with resort_name and parks_list,
 * plus the category inside <noinclude>. Module:Infobox/resort stores its rows
 * from the wrapper's own page, so the parks are named once, here.
 */
const rw = require( './relocate-wikitext.js' );

const SIDE_BOX = 'resort side box';
const CATEGORY = 'Category:Resort side notice templates';
// Module:Infobox/park's own templates, as AddAttractions reads them.
const PARK_INFOBOXES = [ 'infobox amusement park', 'infobox park', 'infobox water park' ];

function normTitle( title ) {
	const t = String( title == null ? '' : title ).replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).trim();
	return t ? t.charAt( 0 ).toUpperCase() + t.slice( 1 ) : '';
}

/** "Template:Alton Towers Resort" → "Alton Towers Resort", the name a page transcludes. */
function templateName( title ) {
	return normTitle( title ).replace( /^Template:\s*/i, '' );
}

/** The words a reader sees: "[[Walt Disney World]]" → "Walt Disney World". */
function plainName( wikitext ) {
	return String( wikitext == null ? '' : wikitext )
		.replace( /\[\[\s*:?([^\]|]*)\|([^\]]*)\]\]/g, '$2' )
		.replace( /\[\[\s*:?([^\]|]*)\]\]/g, '$1' )
		.replace( /'{2,}/g, '' )
		.replace( /\s+/g, ' ' )
		.trim();
}

/** The template title a new resort gets: its name, as the existing wrappers do. */
function suggestTemplateTitle( name ) {
	const plain = plainName( name ).replace( /[#<>[\]|{}]/g, '' ).trim();
	return plain ? 'Template:' + normTitle( plain ) : '';
}

/**
 * One parks_list line → { target, display, raw }. Ported from
 * Module:Infobox/resort parseParksList, so the gadget reads a list the way the
 * box stores it. `raw` is the line without its bullet, written back unchanged
 * when nobody edits the row.
 */
function parseItem( item ) {
	const link = /\[\[\s*:?([^\]|#]*)(?:#[^\]|]*)?(?:\|([^\]]*))?\]\]/.exec( item );
	const target = link ? normTitle( link[ 1 ] ) : '';
	let display = plainName( item );
	if ( display === target ) { display = ''; }
	return { target: target, display: display, raw: item };
}

function parseParksList( raw ) {
	return String( raw == null ? '' : raw ).split( '\n' )
		.map( function ( line ) { return line.replace( /^\s*[*#:;]*\s*/, '' ).trim(); } )
		.filter( Boolean )
		.map( parseItem );
}

/** A label typed into the dialog, made safe to sit inside [[…|label]]. */
function cleanLabel( label ) {
	return String( label == null ? '' : label ).replace( /[[\]|{}]/g, '' ).replace( /\s+/g, ' ' ).trim();
}

/**
 * The bullet list, one park per line. A row nobody touched keeps its original
 * text, so editing one park's label doesn't rewrite every other line.
 * @param {Array<{target, display, raw?, edited?}>} rows
 */
function buildParksList( rows ) {
	return rows.map( function ( row ) {
		if ( row.raw && !row.edited ) { return '* ' + row.raw; }
		const target = normTitle( row.target );
		const label = cleanLabel( row.display );
		if ( !target ) { return label ? '* ' + label : ''; }
		return '* [[' + target + ( label && label !== target ? '|' + label : '' ) + ']]';
	} ).filter( Boolean ).join( '\n' );
}

function sideBoxCall( name, rows ) {
	return '{{Resort side box|resort_name=' + rw.escapeValue( name ) + '\n' +
		'|parks_list=\n' + buildParksList( rows ) + '\n}}';
}

/**
 * Read a wrapper template.
 * @return {?Object} { name, parks } or null when the page has no {{Resort side box}}
 */
function readWrapper( text ) {
	const at = rw.findTopLevel( text, [ SIDE_BOX ] );
	if ( !at.length ) { return null; }
	const tpl = rw.parseTemplate( text, at[ 0 ] );
	if ( !tpl ) { return null; }
	return {
		name: ( rw.getParam( tpl, 'resort_name' ) || '' ).trim(),
		parks: parseParksList( rw.getParam( tpl, 'parks_list' ) )
	};
}

/**
 * The wrapper's text with this name and list. A new wrapper (no text yet) is
 * the call plus its category, as the existing ones are written. An existing
 * one keeps everything outside the call, and gains the category if it lacked
 * it.
 * @return {?string} null when existing text has no {{Resort side box}} to replace
 */
function writeWrapper( text, name, rows ) {
	const call = sideBoxCall( name, rows );
	const category = '<noinclude>[[' + CATEGORY + ']]</noinclude>';
	if ( text == null || text === '' ) { return call + category; }
	const at = rw.findTopLevel( text, [ SIDE_BOX ] );
	if ( !at.length ) { return null; }
	const tpl = rw.parseTemplate( text, at[ 0 ] );
	if ( !tpl ) { return null; }
	let out = text.slice( 0, tpl.start ) + call + text.slice( tpl.end );
	const hasCategory = new RegExp( '\\[\\[\\s*' + CATEGORY.replace( /[ _]/g, '[ _]' ) + '\\s*(\\||\\]\\])', 'i' );
	if ( !hasCategory.test( out ) ) { out = out.replace( /\s*$/, '' ) + category; }
	return out;
}

/** A regex source matching how a page can transclude `name`. */
function callPattern( name ) {
	const t = templateName( name );
	if ( !t ) { return null; }
	const first = t.charAt( 0 );
	const rest = t.slice( 1 ).replace( /[.*+?^${}()|[\]\\]/g, '\\$&' ).replace( / /g, '[ _]+' );
	const head = first.toLowerCase() !== first.toUpperCase() ?
		'[' + first.toUpperCase() + first.toLowerCase() + ']' :
		first.replace( /[.*+?^${}()|[\]\\]/g, '\\$&' );
	return '\\{\\{\\s*(?:[Tt]emplate\\s*:\\s*)?' + head + rest + '\\s*\\}\\}';
}

/** Does the page's own wikitext call this wrapper? */
function hasBox( text, name ) {
	const src = callPattern( name );
	return !!src && new RegExp( src ).test( text );
}

/**
 * Put the box on the line after the park infobox, where every park page with
 * one has it.
 * @return {{text: string}|{error: 'has'|'noinfobox'}}
 */
function insertBox( text, name ) {
	if ( hasBox( text, name ) ) { return { error: 'has' }; }
	const at = rw.findTopLevel( text, PARK_INFOBOXES );
	const tpl = at.length ? rw.parseTemplate( text, at[ 0 ] ) : null;
	if ( !tpl ) { return { error: 'noinfobox' }; }
	return { text: text.slice( 0, tpl.end ) + '\n{{' + templateName( name ) + '}}' + text.slice( tpl.end ) };
}

/**
 * Take the box off a page that is no longer in the resort.
 * @return {?string} null when the page's wikitext doesn't call it
 */
function removeBox( text, name ) {
	const src = callPattern( name );
	if ( !src ) { return null; }
	// The call on a line of its own goes with its line break.
	const own = new RegExp( '(^|\\n)[ \\t]*' + src + '[ \\t]*(\\n|$)' );
	const m = own.exec( text );
	if ( m ) {
		// Keep one of the two breaks around it, or none at the very start.
		const keep = m[ 1 ] && m[ 2 ] ? '\n' : '';
		return text.slice( 0, m.index ) + keep + text.slice( m.index + m[ 0 ].length );
	}
	const inline = new RegExp( src );
	return inline.test( text ) ? text.replace( inline, '' ) : null;
}

module.exports = {
	SIDE_BOX_TITLE: 'Template:Resort side box',
	normTitle: normTitle,
	templateName: templateName,
	plainName: plainName,
	suggestTemplateTitle: suggestTemplateTitle,
	parseParksList: parseParksList,
	buildParksList: buildParksList,
	cleanLabel: cleanLabel,
	readWrapper: readWrapper,
	writeWrapper: writeWrapper,
	hasBox: hasBox,
	insertBox: insertBox,
	removeBox: removeBox
};
