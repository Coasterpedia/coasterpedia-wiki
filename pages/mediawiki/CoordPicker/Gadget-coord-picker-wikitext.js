/**
 * coord-picker-wikitext.js
 *
 * The pure half of the coordinate picker: find the infobox a gap row means, or
 * the one whose coordinate the reader clicked, and write coord_lat /
 * coord_long into it. No mw, no DOM, so the harness runs it
 * under plain node. The template surgery is Relocate's, so a param keeps its
 * layout and nothing else in the article moves.
 */
const wt = require( './relocate-wikitext.js' );

// Every infobox whose own coord_lat / coord_long the gap line reads. Multitrack
// is here, unlike in Relocate: its tracks share one coordinate.
// "infobox coaster" is the one redirect in use (to infobox roller coaster).
const ATTRACTION = [
	'infobox ride', 'infobox roller coaster', 'infobox coaster', 'infobox water slide',
	'infobox coaster multitrack'
];
const PARK = [ 'infobox amusement park' ];

// Where a coordinate goes when the infobox has no slot for it yet.
const ANCHORS = [ 'location', 'park', 'country' ];

function normTitle( title ) {
	const t = String( title || '' ).replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).trim();
	return t.charAt( 0 ).toUpperCase() + t.slice( 1 );
}

// "[[Adventure Island (UK)|Adventure Island]]" → "Adventure Island (UK)"
function linkTarget( value ) {
	const m = /\[\[\s*([^\]|#]+)/.exec( value || '' );
	return m ? normTitle( m[ 1 ] ) : '';
}

/**
 * The infobox to write, on the page a gap row names.
 *
 * A page with several attraction infoboxes is narrowed to the one whose Park
 * links to this park; still ambiguous, it is refused rather than guessed.
 *
 * @param {string} text article wikitext
 * @param {Object} opts { kind: 'park'|'coaster'|'ride'|'slide', park: title }
 * @return {Object} { error } or { tpl, lat, lon } — lat/lon as written now
 */
function locate( text, opts ) {
	const names = opts.kind === 'park' ? PARK : ATTRACTION;
	let found = wt.findTopLevel( text, names ).map( function ( at ) {
		return wt.parseTemplate( text, at );
	} ).filter( Boolean );
	if ( !found.length ) {
		return { error: 'noinfobox' };
	}
	if ( found.length > 1 && opts.kind !== 'park' ) {
		const park = normTitle( opts.park );
		found = found.filter( function ( tpl ) {
			return linkTarget( wt.getParam( tpl, 'park' ) ) === park;
		} );
	}
	if ( found.length !== 1 ) {
		return { error: 'several' };
	}
	const tpl = found[ 0 ];
	return {
		tpl: tpl,
		lat: ( wt.getParam( tpl, 'coord_lat' ) || '' ).trim(),
		lon: ( wt.getParam( tpl, 'coord_long' ) || '' ).trim()
	};
}

// Every template whose coordinate the article shows as a GeoHack link: the
// corner chip of a main infobox, or the row in a past location.
const ANY = ATTRACTION.concat( PARK, [ 'infobox past' ] );

// The page shows each value to six places, so the stored one is within half a
// millionth of it.
function near( value, n ) {
	const v = parseFloat( value );
	return !isNaN( v ) && Math.abs( v - n ) <= 5.0001e-7;
}

/**
 * The infobox whose coordinate the reader clicked, found by that coordinate.
 * Refused when nothing has it any more (edited since the page was rendered),
 * or when two blocks share it.
 *
 * @param {string} text article wikitext
 * @param {number} lat as the page showed it
 * @param {number} lon
 * @return {Object} { error: 'changed'|'several' } or { tpl, lat, lon }
 */
function locateByCoord( text, lat, lon ) {
	const found = wt.findTopLevel( text, ANY ).map( function ( at ) {
		return wt.parseTemplate( text, at );
	} ).filter( function ( tpl ) {
		return tpl && near( wt.getParam( tpl, 'coord_lat' ), lat ) &&
			near( wt.getParam( tpl, 'coord_long' ), lon );
	} );
	if ( !found.length ) {
		return { error: 'changed' };
	}
	if ( found.length > 1 ) {
		return { error: 'several' };
	}
	return {
		tpl: found[ 0 ],
		lat: wt.getParam( found[ 0 ], 'coord_lat' ).trim(),
		lon: wt.getParam( found[ 0 ], 'coord_long' ).trim()
	};
}

/**
 * A degree value as it is written: six places (about 10 cm), trailing zeros
 * dropped, the way Relocate writes one.
 */
function formatCoord( n ) {
	return String( Number( Number( n ).toFixed( 6 ) ) );
}

/**
 * Write the coordinate into the infobox locate() found in the same text.
 * @return {string} the whole article
 */
function apply( text, target, lat, lon ) {
	const tpl = target.tpl;
	let after = null;
	for ( let i = 0; i < ANCHORS.length && !after; i++ ) {
		if ( wt.getParam( tpl, ANCHORS[ i ] ) !== undefined ) {
			after = ANCHORS[ i ];
		}
	}
	wt.setParam( tpl, 'coord_lat', formatCoord( lat ), after ? { after: after } : undefined );
	wt.setParam( tpl, 'coord_long', formatCoord( lon ), { after: 'coord_lat' } );
	return text.slice( 0, tpl.start ) + wt.serialise( tpl ) + text.slice( tpl.end );
}

module.exports = {
	locate: locate,
	locateByCoord: locateByCoord,
	apply: apply,
	formatCoord: formatCoord,
	linkTarget: linkTarget
};
