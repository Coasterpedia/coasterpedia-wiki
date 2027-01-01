// Register the preference
mw.hook( 'citizen.preferences.register' ).add( function ( register ) {
	register( {
		preferences: {
			units: {
				section: 'appearance',
				type: 'select',
				options: [
					{ value: 'default',  label: 'Default'  },
					{ value: 'metric',   label: 'Metric'   },
					{ value: 'imperial', label: 'Imperial' }
				],
				label: 'Units',
				description: 'Units to display measurements in'
			}
		}
	} );
} );

// React to preference changes — update cookie then broadcast via hook
mw.hook( 'citizen.preferences.changed' ).add( function ( featureName, value ) {
	if ( featureName === 'units' ) {
		// Only a change to what is saved counts, so the panel restoring the
		// preference as a page loads is never a switch.
		if ( value !== mw.cookie.get( 'unitsPref', '' ) ) {
			countSwitch( 'Saved preference', value );
		}
		setPrefCookie( value );
	}
} );

// A Matomo event, queued until matomo.js loads.
function countSwitch( action, system ) {
	( window._paq = window._paq || [] ).push( [ 'trackEvent', 'Units', action, system ] );
}

// The units THIS PAGE shows, saved or not: a preference change and an on-page
// switch both fire it. Other gadgets fire it too -- AttractionBrowser does
// after rendering new results, so its spans convert.
mw.hook( 'coasterpedia.units.changed' ).add( function ( pref ) {
	syncControl( pref );
	switchUnits( pref );
} );

// ── Static page content (captured at load time) ───────────────────────────

var staticContentEl = document.getElementById( 'mw-content-text' );
var staticLengthEls = staticContentEl
	? staticContentEl.getElementsByClassName( 'convertable-length' )
	: [];

// For static (non-dynamic) elements that don't have data-original, capture
// the initial innerHTML now so "default" can restore it.
Array.prototype.forEach.call( staticLengthEls, function ( el ) {
	if ( !el.getAttribute( 'data-original' ) ) {
		el.setAttribute( 'data-original', el.innerHTML );
	}
} );

jQuery( document ).ready( function () {
	buildInfoboxTracks();
	buildUnitTracks();
	switchInitial();
} );

// ── The Metric | Imperial tracks ──────────────────────────────────────────
/*
 * Two surfaces carry one: an infobox's spec heading, and a page that leads
 * with figures (Module:RankingsTable leaves an empty .cp-units__slot beside its
 * other switchers).
 *
 * A track changes THIS PAGE ONLY. It writes no cookie: the saved preference is
 * Citizen's appearance panel and nothing else, so a misclick or a one-off look
 * is gone on the next article instead of quietly following the reader
 * everywhere. A preference change still moves every track, through the hook.
 *
 * Two options, not the panel's three: a track shows what the figures beside it
 * ARE. With no preference that is the system they were entered in; mixed entry
 * presses neither. Pressing the pressed option does nothing. A t-segmented
 * track: Common.js slides the selection by watching aria-pressed.
 */
var SYSTEM_LABELS = [ [ 'metric', 'Metric' ], [ 'imperial', 'Imperial' ] ];

function buildTrack() {
	var track = document.createElement( 'div' );
	track.className = 't-segmented cp-units__track';
	track.setAttribute( 'role', 'group' );
	track.setAttribute( 'aria-label', 'Units on this page' );
	SYSTEM_LABELS.forEach( function ( pair ) {
		var option = document.createElement( 'button' );
		option.type = 'button';
		option.className = 't-segmented__option';
		option.setAttribute( 'data-units', pair[ 0 ] );
		option.textContent = pair[ 1 ];
		option.addEventListener( 'click', function () {
			if ( option.getAttribute( 'aria-pressed' ) === 'true' ) return;
			countSwitch( 'Switch on page', pair[ 0 ] );
			mw.hook( 'coasterpedia.units.changed' ).fire( pair[ 0 ] );
		} );
		track.appendChild( option );
	} );
	return track;
}

/*
 * The typed infoboxes leave empty <span id="units-dummy"> / "units-dummy2" in
 * their section headings (Module:Infobox/coaster, /ride, /water slide and the
 * three products). The track goes in the first whose section holds a figure
 * that converts -- a product's Details has none, its Specifications does --
 * else the first: a coaster's figures sit in the tiles above its
 * Specifications. None at all in an infobox with nothing to convert.
 * Module:Infobox/styles.css lays the marked heading out as a row.
 */
function buildInfoboxTracks() {
	Array.prototype.forEach.call( document.querySelectorAll( '.infobox' ), function ( box ) {
		if ( box.getElementsByClassName( 'cp-units__track' ).length ||
			!box.getElementsByClassName( 'convertable-length' ).length ) return;
		var dummies = Array.prototype.filter.call( box.querySelectorAll( '[id^="units-dummy"]' ), function ( dummy ) {
			return dummy.parentNode.classList.contains( 'infobox__sectionTitle' );
		} );
		var dummy = dummies.filter( function ( d ) {
			return d.closest( '.infobox__section' ).getElementsByClassName( 'convertable-length' ).length;
		} )[ 0 ] || dummies[ 0 ];
		if ( !dummy ) return;
		dummy.parentNode.classList.add( 'infobox__sectionTitle--units' );
		dummy.appendChild( buildTrack() );
	} );
}

function buildUnitTracks() {
	Array.prototype.forEach.call( document.getElementsByClassName( 'cp-units__slot' ), function ( slot ) {
		if ( slot.firstChild ) return;
		slot.appendChild( buildTrack() );
	} );
	syncControl( mw.cookie.get( 'unitsPref', '' ) || 'default' );
}

/** Keep every track showing what its figures are, however that changed. */
function syncControl( pref ) {
	var content = document.getElementById( 'mw-content-text' ) || document.body;
	Array.prototype.forEach.call( document.getElementsByClassName( 'cp-units__track' ), function ( track ) {
		var shown = pref === 'metric' || pref === 'imperial' ?
			pref : enteredSystem( track.closest( '.infobox, .cp-rk' ) || content );
		Array.prototype.forEach.call( track.getElementsByClassName( 't-segmented__option' ), function ( option ) {
			option.setAttribute( 'aria-pressed',
				option.getAttribute( 'data-units' ) === shown ? 'true' : 'false' );
		} );
	} );
}

/**
 * The one system every convertible figure in `scope` was entered in.
 *
 * @param {Element} scope
 * @return {string|null}  'metric', 'imperial', or null for mixed or none
 */
function enteredSystem( scope ) {
	var found = {};
	Array.prototype.forEach.call( scope.getElementsByClassName( 'convertable-length' ), function ( el ) {
		var original = el.getAttribute( 'data-original' ) || el.innerHTML;
		var parts = readParts( original );
		var system = parts ?
			( UNITS[ parts.unit ] || {} ).system :
			el.getAttribute( 'data-unit' ) || detectSystem( original );
		if ( system ) found[ system ] = true;
	} );
	var systems = Object.keys( found );
	return systems.length === 1 ? systems[ 0 ] : null;
}

// ── Citizen's preference store ────────────────────────────────────────────
/*
 * The units preference is also registered with Citizen's appearance panel, which
 * keeps its state in MediaWiki's client-preferences store. That panel is
 * lazy-loaded and reads the store when it mounts, so writing it here is what
 * stops the two controls disagreeing until the next page load.
 *
 * Mirrors skins.citizen.preferences' own clientPrefs polyfill rather than
 * calling mw.user.clientPrefs.set(), because core's setter refuses a feature
 * with no existing class on <html> — exactly the first-time case here.
 *
 * The cookie stays the source of truth; this is the same value written again,
 * where the skin can see it.
 */
var CLIENTPREF_STORAGE = 'mwclientpreferences';
var CLIENTPREF_SUFFIX = '-clientpref-';

function writeClientPref( feature, value ) {
	// Same guards the skin applies; our values are all plain words.
	if ( !/^[a-zA-Z0-9-]+$/.test( feature ) || !/^[a-zA-Z0-9]+$/.test( value ) ) return;

	var classes = document.documentElement.classList;
	var prefix = feature + CLIENTPREF_SUFFIX;
	Array.prototype.slice.call( classes ).forEach( function ( name ) {
		if ( name.indexOf( prefix ) === 0 ) classes.remove( name );
	} );
	classes.add( prefix + value );

	// Persistence only — the class above is what the panel actually reads, so
	// a wiki without mediawiki.storage still gets a consistent panel.
	if ( !mw.storage || !mw.storage.set ) return;
	var data = {};
	( mw.storage.get( CLIENTPREF_STORAGE ) || '' ).split( ',' ).forEach( function ( pair ) {
		var m = /^([\w-]+)-clientpref-(\w+)$/.exec( pair );
		if ( m ) data[ m[ 1 ] ] = m[ 2 ];
	} );
	data[ feature ] = value;
	mw.storage.set( CLIENTPREF_STORAGE, Object.keys( data ).map( function ( key ) {
		return key + CLIENTPREF_SUFFIX + data[ key ];
	} ).join( ',' ) );
}

// ── Core functions ────────────────────────────────────────────────────────

function switchInitial() {
	// mw.cookie.get's second argument is the cookie PREFIX, not a default: with
	// no cookie this read null, not '', got past the guard, and every
	// structured figure was flipped to the other system for every reader who
	// had never chosen -- convertParts( parts, null ) matches no system.
	var pref = mw.cookie.get( 'unitsPref', '' ) || '';
	if ( pref === '' ) return;
	syncControl( pref );
	// Seeds the skin's store for readers whose preference predates it, so the
	// appearance panel opens showing what the page is actually displaying.
	writeClientPref( 'units', pref );
	switchUnits( pref );
}

function setPrefCookie( unitPref ) {
	mw.cookie.set( 'unitsPref', unitPref, { expires: 24 * 60 * 60 * 1000, prefix: '' } );
	writeClientPref( 'units', unitPref );
	// Broadcast so AttractionBrowser and other listeners can react
	mw.hook( 'coasterpedia.units.changed' ).fire( unitPref );
	// switchUnits is also called via the hook above, but fire it directly
	// in case no hook listener is registered yet on older pages.
	switchUnits( unitPref );
}

/**
 * Convert all .convertable-length elements on the page.
 * Supports three modes, in order of preference:
 *   1. Structured (.cp-value / .cp-unit children): the number and the unit are
 *      rewritten span by span, so the infobox's "big number, small unit"
 *      styling survives the switch. See Module:Infobox/common.
 *   2. New (data-unit / data-original): uses attributes for reliable detection and reset.
 *   3. Legacy (innerHTML string matching): for existing page content without attributes.
 *
 * @param {string} [prefOverride]  If provided, use this pref instead of reading the cookie.
 */
function switchUnits( prefOverride ) {
	var pref = prefOverride !== undefined
		? prefOverride
		: ( mw.cookie.get( 'unitsPref', '' ) || 'default' );

	// Collect all convertable elements across the whole page (static + dynamic)
	var allEls = document.getElementsByClassName( 'convertable-length' );

	Array.prototype.forEach.call( allEls, function ( el ) {
		// Ensure data-original is set (may have been added dynamically after initial scan)
		if ( !el.getAttribute( 'data-original' ) ) {
			el.setAttribute( 'data-original', el.innerHTML );
		}

		var original = el.getAttribute( 'data-original' );
		var dataUnit = el.getAttribute( 'data-unit' ); // 'metric' or 'imperial' or null

		// ── Structured measurement ──────────────────────────────────────
		// Read the number and unit out of the *original* markup, never out of
		// the current DOM, so repeated switches never compound a rounding.
		// A null result means "not structured", and a null conversion means
		// "already in the target system, or a unit we don't convert" — both
		// restore the original markup verbatim.
		if ( el.getElementsByClassName( 'cp-value' ).length ) {
			var parts = pref === 'default' ? null : readParts( original );
			var converted = parts && convertParts( parts, pref );
			if ( converted ) {
				writeParts( el, converted );
			} else {
				el.innerHTML = original;
			}
			return;
		}

		if ( pref === 'default' ) {
			el.innerHTML = original;
			return;
		}

		// Determine what system the original value is in
		var originalSystem = dataUnit || detectSystem( original );

		if ( pref === 'metric' ) {
			if ( originalSystem === 'metric' ) {
				el.innerHTML = original;
			} else {
				el.innerHTML = convertToMetric( original );
			}
		} else if ( pref === 'imperial' ) {
			if ( originalSystem === 'imperial' ) {
				el.innerHTML = original;
			} else {
				el.innerHTML = convertToImperial( original );
			}
		}
	} );
}

// ── Structured measurements ───────────────────────────────────────────────
/*
 * Module:Infobox/common renders every measurement as
 *
 *   <span class="convertable-length"
 *     ><span class="cp-value">35.5</span
 *     ><span class="cp-unit">&nbsp;metres</span></span>
 *
 * so Module:Infobox/styles.css can give the number weight and let the unit
 * recede. Converting one means rewriting those two spans in place — assigning a
 * plain string to the wrapper's innerHTML, as the legacy path below does, throws
 * the structure and its styling away on the first switch. The separating space
 * is the leading &nbsp; inside .cp-unit, so it is written back with the unit.
 *
 * Each unit maps to its counterpart in the same register: short stays short,
 * long stays long. Anything not in the table is left untouched.
 */
var UNITS = {
	// metric
	'm':            { system: 'metric', to: 'ft',     factor: 3.28084 },
	'metre':        { system: 'metric', to: 'feet',   factor: 3.28084 },
	'metres':       { system: 'metric', to: 'feet',   factor: 3.28084 },
	'meter':        { system: 'metric', to: 'feet',   factor: 3.28084 },
	'meters':       { system: 'metric', to: 'feet',   factor: 3.28084 },
	'km':           { system: 'metric', to: 'mi',     factor: 0.621371 },
	'kilometre':    { system: 'metric', to: 'miles',  factor: 0.621371 },
	'kilometres':   { system: 'metric', to: 'miles',  factor: 0.621371 },
	'kilometer':    { system: 'metric', to: 'miles',  factor: 0.621371 },
	'kilometers':   { system: 'metric', to: 'miles',  factor: 0.621371 },
	'km/h':         { system: 'metric', to: 'mph',    factor: 0.621371 },
	'kph':          { system: 'metric', to: 'mph',    factor: 0.621371 },
	'cm':           { system: 'metric', to: 'in',     factor: 0.393701, decimals: 1 },
	'centimetres':  { system: 'metric', to: 'inches', factor: 0.393701, decimals: 1 },
	'centimeters':  { system: 'metric', to: 'inches', factor: 0.393701, decimals: 1 },
	'kg':           { system: 'metric', to: 'lb',     factor: 2.20462 },
	'kilograms':    { system: 'metric', to: 'pounds', factor: 2.20462 },
	// imperial
	'ft':           { system: 'imperial', to: 'm',      factor: 0.3048 },
	'foot':         { system: 'imperial', to: 'metres', factor: 0.3048 },
	'feet':         { system: 'imperial', to: 'metres', factor: 0.3048 },
	'mi':           { system: 'imperial', to: 'km',     factor: 1.60934 },
	'mile':         { system: 'imperial', to: 'km',     factor: 1.60934 },
	'miles':        { system: 'imperial', to: 'km',     factor: 1.60934 },
	'mph':          { system: 'imperial', to: 'km/h',   factor: 1.60934 },
	'in':           { system: 'imperial', to: 'cm',     factor: 2.54 },
	'inch':         { system: 'imperial', to: 'cm',     factor: 2.54 },
	'inches':       { system: 'imperial', to: 'cm',     factor: 2.54 },
	'lb':           { system: 'imperial', to: 'kg',     factor: 0.453592 },
	'lbs':          { system: 'imperial', to: 'kg',     factor: 0.453592 },
	'pound':        { system: 'imperial', to: 'kg',     factor: 0.453592 },
	'pounds':       { system: 'imperial', to: 'kg',     factor: 0.453592 }
};

// One detached node to parse data-original into; never inserted in the page.
var parseHost = document.createElement( 'span' );

/**
 * Pull { number, unit } out of a structured element's original markup.
 *
 * @param {string} originalHtml  the element's data-original
 * @return {Object|null}  null when the markup isn't a parseable measurement
 */
function readParts( originalHtml ) {
	parseHost.innerHTML = originalHtml;
	var valueEl = parseHost.getElementsByClassName( 'cp-value' )[ 0 ];
	if ( !valueEl ) return null;
	var number = parseFloat( ( valueEl.textContent || '' ).replace( /,/g, '' ) );
	if ( isNaN( number ) ) return null;
	var unitEl = parseHost.getElementsByClassName( 'cp-unit' )[ 0 ];
	var unitText = unitEl ? ( unitEl.textContent || '' ) : '';
	return {
		number: number,
		unit: unitText.replace( /\u00a0/g, ' ' ).trim().toLowerCase(),
		// Whatever separated the unit from the number stays exactly as it was:
		// an inline item carries a leading &nbsp; inside .cp-unit, a hero
		// cell's sub-line sits on its own line and carries none. Reproducing
		// it means a rewrite never invents or drops a space.
		prefix: /^\s*/.exec( unitText )[ 0 ]
	};
}

/**
 * Convert a parsed measurement into the wanted system.
 *
 * @param {Object} parts  from readParts()
 * @param {string} pref   'metric' or 'imperial'
 * @return {Object|null}  null when the unit is unknown or already in `pref`
 */
function convertParts( parts, pref ) {
	var info = UNITS[ parts.unit ];
	if ( !info || info.system === pref ) return null;
	return {
		number: parts.number * info.factor,
		unit: info.to,
		prefix: parts.prefix,
		decimals: info.decimals || 0
	};
}

/** Write a converted measurement back into the element's two spans. */
function writeParts( el, parts ) {
	var valueEl = el.getElementsByClassName( 'cp-value' )[ 0 ];
	var unitEl = el.getElementsByClassName( 'cp-unit' )[ 0 ];
	if ( !valueEl ) return;
	valueEl.textContent = formatNumber( parts.number, parts.decimals );
	// parts.prefix is the original separator \u2014 a non-breaking space for an
	// inline item (it belongs to the unit so that hiding a unit hides its
	// space too), nothing for a hero cell's sub-line.
	if ( unitEl ) unitEl.textContent = parts.prefix + parts.unit;
}

/** Round to `decimals` places and group thousands, as the modules do. */
function formatNumber( n, decimals ) {
	var fixed = decimals > 0 ? n.toFixed( decimals ) : String( Math.round( n ) );
	var bits = fixed.split( '.' );
	bits[ 0 ] = bits[ 0 ].replace( /\B(?=(\d{3})+(?!\d))/g, ',' );
	return bits.join( '.' );
}

/**
 * Detect the unit system of a string by looking for known unit tokens.
 * Returns 'imperial', 'metric', or null (unknown).
 */
function detectSystem( str ) {
	if ( /\b(feet|foot|ft|mph|inch(?:es)?|miles?|mi|lbs?)\b/i.test( str ) ) return 'imperial';
	if ( /\b(meters?|metres?|km\/h|km|cm|kg)\b/i.test( str ) ) return 'metric';
	if ( /(^|\s)\d+(?:\.\d+)?\s*m(\s|$)/.test( str ) ) return 'metric';
	return null;
}

/** Convert imperial string to display metric unit word for data-original matching. */
function toMetricWord( unit ) {
	return { ft: 'meters', feet: 'meters', foot: 'meters', mph: 'km/h', mi: 'km', miles: 'km', 'in': 'cm', lb: 'kg', lbs: 'kg' }[ unit.toLowerCase() ] || unit;
}

/** Convert a metric string to imperial, preserving long/short style of the original. */
function convertToImperial( str ) {
	var n = parseFloat( str.replace( /[^0-9.]/g, '' ) );
	if ( isNaN( n ) ) return str;
	var long = /\b(meters?|metres?)\b/i.test( str );
	var bare = /(^|\s)\d+(?:\.\d+)?\s*m(\s|$)/.test( str );
	if ( long || bare )
		return Math.round( n * 3.28084 ) + ( long ? ' feet' : ' ft' );
	if ( /\bkm\/h\b/i.test( str ) )
		return Math.round( n * 0.621371 ) + ' mph';
	if ( /\bkm\b/i.test( str ) )
		return Math.round( n * 0.621371 ) + ( /\bkilomet/i.test( str ) ? ' miles' : ' mi' );
	if ( /\bcm\b/i.test( str ) )
		return ( Math.round( n * 0.393701 * 10 ) / 10 ) + ' in';
	if ( /\bkg\b/i.test( str ) )
		return Math.round( n * 2.20462 ) + ' lb';
	return str;
}

/** Convert an imperial string to metric, preserving long/short style of the original. */
function convertToMetric( str ) {
	var n = parseFloat( str.replace( /[^0-9.]/g, '' ) );
	if ( isNaN( n ) ) return str;
	if ( /\b(feet|foot)\b/i.test( str ) )
		return Math.round( n * 0.3048 ) + ' meters';
	if ( /\bft\b/i.test( str ) )
		return Math.round( n * 0.3048 ) + ' m';
	if ( /\bmph\b/i.test( str ) )
		return Math.round( n * 1.60934 ) + ' km/h';
	if ( /\bmiles?\b/i.test( str ) )
		return Math.round( n * 1.60934 ) + ' km';
	if ( /\bmi\b/i.test( str ) )
		return Math.round( n * 1.60934 ) + ' km';
	if ( /\binches?\b/i.test( str ) )
		return Math.round( n * 2.54 ) + ' cm';
	if ( /\bin\b/i.test( str ) )
		return Math.round( n * 2.54 ) + ' cm';
	if ( /\blbs?\b/i.test( str ) )
		return Math.round( n / 2.20462 ) + ' kg';
	return str;
}
