/**
 * article-creator-catalogue.js — Gadget:ArticleCreator
 *
 * What the creator asks and where each answer goes. Pure: no mw, no DOM, so
 * the harness can run it in node.
 *
 * Each preload takes its prefilled values as $1, $2… (DR-008 §2.7). The order
 * is fixed per family, and the no-JS fallback pages pass the same number of
 * empty values, or the editor shows a literal "$1":
 *
 *   attraction  $1 name, $2 park, $3 location, $4 state, $5 country, $6 units
 *   product     $1 name, $2 manufacturer
 *   park        $1 name
 *   person      $1 name
 *   none        (no placeholders)
 */
( function ( root ) {
	'use strict';

	const SIGNS = 'Use the name on the park’s signs.';
	const MAKER = 'Use the name the manufacturer sells it under.';

	// Type marks: the three mode-invariant type colours (DR-001). Always beside
	// the option's own word, never alone.
	const COASTER = 'coaster';
	const RIDE = 'ride';
	const SLIDE = 'slide';

	const KINDS = [
		{
			id: 'attraction', label: 'Attraction', desc: 'A roller coaster, ride or water slide',
			question: 'What kind of attraction?',
			options: [
				{ id: 'roller', label: 'Roller coaster', desc: 'Lifted or launched, then runs on gravity', type: COASTER,
					nameQuestion: 'What is the roller coaster called?', help: SIGNS, family: 'attraction',
					preload: 'Template:CreateArticleCoaster' },
				{ id: 'powered', label: 'Powered coaster', desc: 'Motors in the train drive it round the whole track', type: COASTER,
					nameQuestion: 'What is the coaster called?', help: SIGNS, family: 'attraction',
					preload: 'Template:CreateArticlePoweredCoaster' },
				{ id: 'alpine', label: 'Alpine coaster', desc: 'Runs down a hillside, and riders work their own brakes', type: COASTER,
					nameQuestion: 'What is the alpine coaster called?', help: SIGNS, family: 'attraction',
					preload: 'Template:CreateArticleAlpineCoaster' },
				{ id: 'ride', label: 'Ride', desc: 'Any other ride, such as a drop tower or a Ferris wheel', type: RIDE,
					nameQuestion: 'What is the ride called?', help: SIGNS, family: 'attraction',
					preload: 'Template:CreateArticleRide' },
				{ id: 'slide', label: 'Water slide', desc: 'A slide at a water park, pool or hotel', type: SLIDE,
					nameQuestion: 'What is the water slide called?', help: SIGNS, family: 'attraction',
					preload: 'Template:CreateArticleWaterSlide' }
			]
		},
		{
			id: 'park', label: 'Park', desc: 'An amusement park or water park',
			question: 'What kind of park?',
			options: [
				{ id: 'amusement', label: 'Amusement park', desc: 'Rides and attractions, including theme parks',
					nameQuestion: 'What is the park called?', help: 'Use the park’s current name.', family: 'park',
					preload: 'Template:CreateArticlePark' },
				{ id: 'water', label: 'Water park', desc: 'Mostly slides and pools',
					nameQuestion: 'What is the water park called?', help: 'Use the park’s current name.', family: 'park',
					preload: 'Template:CreateArticlePark water park' }
			]
		},
		{
			id: 'product', label: 'Product', desc: 'A model a manufacturer sells, such as the Vekoma Boomerang',
			question: 'What kind of product?',
			options: [
				{ id: 'coaster', label: 'Roller coaster', desc: 'A coaster model', type: COASTER,
					nameQuestion: 'What is the product called?', help: MAKER, family: 'product',
					preload: 'Template:CreateArticleCoasterProduct',
					preloadSizes: 'Template:CreateArticleCoasterProductVariants' },
				{ id: 'ride', label: 'Ride', desc: 'Any other ride model', type: RIDE,
					nameQuestion: 'What is the product called?', help: MAKER, family: 'product',
					preload: 'Template:CreateArticleRideProduct',
					preloadSizes: 'Template:CreateArticleRideProductVariants' },
				{ id: 'slide', label: 'Water slide', desc: 'A water slide model', type: SLIDE,
					nameQuestion: 'What is the product called?', help: MAKER, family: 'product',
					preload: 'Template:CreateArticleWaterSlideProduct',
					preloadSizes: 'Template:CreateArticleWaterSlideProductVariants' }
			]
		},
		{
			id: 'people', label: 'Company or person', desc: 'A manufacturer, or a person such as a ride designer',
			question: 'Which is it?',
			options: [
				// Template:CreateArticleManufacturer's |name= holds a heading, not the
				// company's name, so this preload takes no values.
				{ id: 'manufacturer', label: 'Manufacturer', desc: 'A company that builds rides or slides',
					nameQuestion: 'What is the company called?', help: 'Use the company’s current name.', family: 'none',
					preload: 'Template:CreateArticleManufacturer' },
				{ id: 'person', label: 'Person', desc: 'Such as a designer, engineer or park founder',
					nameQuestion: 'What is their name?', help: 'Use the name they are best known by.', family: 'person',
					preload: 'Template:CreateArticlePerson' }
			]
		},
		{
			id: 'other', label: 'Something else', desc: 'A plain article with no infobox',
			question: '',
			options: [],
			direct: { id: 'other', nameQuestion: 'What is the article called?', help: '', family: 'none',
				preload: 'Template:CreateArticleOther' }
		}
	];

	function findKind( id ) {
		return KINDS.filter( function ( k ) { return k.id === id; } )[ 0 ] || null;
	}

	/** The option the name step is for, or null while a question is unanswered. */
	function target( kindId, optionId ) {
		const kind = findKind( kindId );
		if ( !kind ) { return null; }
		if ( !kind.options.length ) { return kind.direct; }
		return kind.options.filter( function ( o ) { return o.id === optionId; } )[ 0 ] || null;
	}

	function clean( v ) {
		// A pipe would split the value in two on the way to VisualEditor's API.
		return String( v || '' ).replace( /\|/g, '' ).trim();
	}

	/** "Corkscrew (Cedar Point)" -> "Corkscrew": the infobox name is bare. */
	function bareName( title ) {
		return clean( title ).replace( /\s*\([^()]*\)\s*$/, '' );
	}

	/** "Happy Valley (Wuhan)" -> "Happy Valley": what a piped park link shows. */
	function linkText( page ) {
		return clean( page ).replace( /\s*\([^()]*\)\s*$/, '' );
	}

	/**
	 * A park title as it goes inside an attraction's brackets:
	 * "Happy Valley (Wuhan)" -> "Happy Valley Wuhan", as in
	 * "Big Pendulum (Happy Valley Chengdu)". Never brackets inside brackets.
	 */
	function qualifier( page ) {
		return clean( page ).replace( /\s*\(([^()]*)\)/g, ' $1' ).replace( /\s+/g, ' ' ).trim();
	}

	/**
	 * Titles are case-sensitive after the first letter, so "Water Slide" is
	 * free while "Water slide" exists. The check asks for these spellings too.
	 */
	function titleVariants( title ) {
		const t = clean( title );
		if ( !t ) { return []; }
		const up = function ( s ) { return s.charAt( 0 ).toUpperCase() + s.slice( 1 ); };
		const out = [ up( t ), up( t.toLowerCase() ), t.split( ' ' ).map( up ).join( ' ' ) ];
		return out.filter( function ( v, i ) { return out.indexOf( v ) === i; } );
	}

	function same( a, b ) {
		return String( a ).toLowerCase() === String( b ).toLowerCase();
	}

	/**
	 * What the title check tells the reader. Pure, so the harness can run
	 * every case.
	 *
	 * @param {Object} a
	 * @param {string} a.title    the page title the reader is about to create
	 * @param {Object} a.opt      a target()
	 * @param {Object|null} a.park
	 * @param {Object} a.info     from titleInfo(): { invalid, exact, siblings }
	 *   exact: null, or { title, target, ns, disambig } for the first spelling
	 *   that exists, after redirects. siblings: titles "Name (…)" that exist.
	 * @return {Object} { state, … }
	 *   state  free | invalid | taken | needsQualifier
	 *   reason (needsQualifier) disambig | exists | siblings
	 *   open   a page to offer as "open it and add to it", or ''
	 *   suggestion, suggestionTaken, yearExample, count
	 */
	function judgeTitle( a ) {
		const info = a.info || {};
		const r = { state: 'free', reason: '', exact: '', open: '', count: 0,
			suggestion: '', suggestionTaken: false, yearExample: '' };
		if ( info.invalid ) { r.state = 'invalid'; return r; }

		const attraction = a.opt && a.opt.family === 'attraction';
		const bare = bareName( a.title );
		const q = attraction && a.park && a.park.page ? qualifier( a.park.page ) : '';
		const bracketed = !same( bare, clean( a.title ) );
		const siblings = info.siblings || [];

		if ( q && bare && !bracketed ) {
			r.suggestion = bare.charAt( 0 ).toUpperCase() + bare.slice( 1 ) + ' (' + q + ')';
			r.suggestionTaken = siblings.some( function ( s ) { return same( s, r.suggestion ); } );
		}
		// The page the reader would duplicate: the suggestion if it exists, or
		// the title itself when it already carries the brackets.
		const atPark = r.suggestionTaken ? r.suggestion : ( bracketed && q ? clean( a.title ) : '' );
		if ( atPark ) {
			r.yearExample = atPark.replace( /\)\s*$/, '' ) + '; opened …)';
		}

		const ex = info.exact;
		if ( ex && ex.disambig ) {
			r.state = 'needsQualifier';
			r.reason = 'disambig';
			r.exact = ex.title;
		} else if ( ex && ex.ns === 0 ) {
			r.state = 'taken';
			r.exact = ex.title;
			r.open = ex.target;
		} else if ( ex ) {
			// Taken by a redirect out of the articles ("Water slide" leads to the
			// guide): nothing to add to, so the name needs brackets.
			r.state = 'needsQualifier';
			r.reason = 'exists';
			r.exact = ex.title;
		} else if ( siblings.length && !bracketed ) {
			r.state = 'needsQualifier';
			r.reason = 'siblings';
			r.count = siblings.length;
		}
		return r;
	}

	/** "Junior Coaster" + "Vekoma" -> "Junior Coaster (Vekoma product)" */
	function productTitle( name, maker ) {
		name = clean( name );
		maker = clean( maker );
		return name && maker ? name + ' (' + maker + ' product)' : '';
	}

	/**
	 * Where the attraction is, as infobox values. Module:Travelling.classify
	 * reads them back (DR-006): a linked Park is a park, Park "Standalone" is
	 * standalone, a Location starting "travel" is travelling.
	 *
	 * @param {Object|null} park
	 *   { kind: 'existing'|'redlink'|'custom', page, location?, state?, country? }
	 *   or { kind: 'travelling' } or { kind: 'standalone' }
	 * @return {{park: string, location: string, state: string, country: string, units: string}}
	 */
	function placeValues( park ) {
		const out = { park: '', location: '', state: '', country: '', units: 'metric' };
		if ( !park ) { return out; }
		if ( park.kind === 'travelling' ) {
			out.location = 'Travelling';
			return out;
		}
		if ( park.kind === 'standalone' ) {
			out.park = 'Standalone';
			return out;
		}
		// "[[Happy Valley (Wuhan)|Happy Valley]]": the infobox shows the park's
		// name, not its disambiguation.
		const page = clean( park.page );
		const shown = linkText( page );
		out.park = !page ? '' : shown && shown !== page ? '[[' + page + '|' + shown + ']]' : '[[' + page + ']]';
		out.location = clean( park.location );
		out.country = clean( park.country );
		// State is a US field: Cargo carries it for USA parks only.
		out.state = out.country === 'USA' ? clean( park.state ) : '';
		out.units = out.country === 'USA' ? 'imperial' : 'metric';
		return out;
	}

	/**
	 * The values for the preload's $1, $2…, in its family's order.
	 * @param {Object} opt   a target()
	 * @param {Object} a     { title, park, maker }
	 * @return {string[]}
	 */
	function preloadParams( opt, a ) {
		const name = bareName( a.title );
		switch ( opt.family ) {
			case 'attraction': {
				const p = placeValues( a.park );
				return [ name, p.park, p.location, p.state, p.country, p.units ];
			}
			case 'product':
				return [ name, clean( a.maker ) ];
			case 'park':
			case 'person':
				return [ name ];
			default:
				return [];
		}
	}

	/** The rows "we'll fill in" shows for a chosen park. */
	function prefillRows( park ) {
		if ( !park ) { return []; }
		const p = placeValues( park );
		const rows = [];
		if ( park.kind === 'travelling' ) { return [ { label: 'Location', value: 'Travelling' } ]; }
		if ( park.kind === 'standalone' ) { return [ { label: 'Park', value: 'Standalone' } ]; }
		rows.push( { label: 'Park', value: clean( park.page ) } );
		if ( p.location ) { rows.push( { label: 'Location', value: p.location } ); }
		if ( p.state ) { rows.push( { label: 'State', value: p.state } ); }
		if ( p.country ) {
			rows.push( { label: 'Country', value: p.country } );
			rows.push( { label: 'Units', value: p.units === 'imperial' ? 'Imperial' : 'Metric' } );
		}
		return rows;
	}

	/**
	 * Query for the edit link. `preloadparams` is an array; queryString()
	 * writes it as preloadparams[]=…, the form InputBox sends.
	 */
	function editQuery( opt, a, editor ) {
		const q = editor === 'source' ? { action: 'edit' } : { veaction: 'edit' };
		q.preload = ( opt.preloadSizes && a.sizes === 'several' ) ? opt.preloadSizes : opt.preload;
		const params = preloadParams( opt, a );
		if ( params.length ) { q.preloadparams = params; }
		// Unchanged from the old InputBoxes, so DR-008's count of creations made
		// through the creator carries on.
		q.summary = 'Created with Article Creator';
		return q;
	}

	/**
	 * editQuery() as a query string. Written out here rather than left to
	 * mw.util.getUrl, so an array always becomes preloadparams[]=… and an
	 * empty value is kept: dropping one would shift every later $n.
	 */
	function queryString( q ) {
		return Object.keys( q ).map( function ( k ) {
			const v = q[ k ];
			if ( Array.isArray( v ) ) {
				return v.map( function ( x ) {
					return encodeURIComponent( k ) + '%5B%5D=' + encodeURIComponent( x );
				} ).join( '&' );
			}
			return encodeURIComponent( k ) + '=' + encodeURIComponent( v );
		} ).join( '&' );
	}

	/** Contains-match with prefix hits first, as the browser's search ranks. */
	function rankByName( list, query, limit ) {
		const q = String( query || '' ).trim().toLowerCase();
		if ( !q ) { return []; }
		return list
			.map( function ( name ) { return { name: name, at: name.toLowerCase().indexOf( q ) }; } )
			.filter( function ( r ) { return r.at >= 0; } )
			.sort( function ( x, y ) {
				return ( ( x.at === 0 ? 0 : 1 ) - ( y.at === 0 ? 0 : 1 ) ) ||
					x.name.localeCompare( y.name );
			} )
			.slice( 0, limit || 8 )
			.map( function ( r ) { return r.name; } );
	}

	const api = {
		KINDS: KINDS,
		TYPE_CLASS: { coaster: 'coaster', ride: 'ride', slide: 'slide' },
		findKind: findKind,
		target: target,
		bareName: bareName,
		linkText: linkText,
		qualifier: qualifier,
		titleVariants: titleVariants,
		judgeTitle: judgeTitle,
		productTitle: productTitle,
		placeValues: placeValues,
		preloadParams: preloadParams,
		prefillRows: prefillRows,
		editQuery: editQuery,
		queryString: queryString,
		rankByName: rankByName
	};

	if ( typeof module !== 'undefined' && module.exports ) {
		module.exports = api;
	} else {
		root.ArticleCreatorCatalogue = api;
	}
}( this ) );
