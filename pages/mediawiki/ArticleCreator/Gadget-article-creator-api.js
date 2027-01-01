/**
 * article-creator-api.js — Gadget:ArticleCreator
 *
 * Three reads, each safe to fail: the creator still works with what the
 * reader types.
 *
 *   searchParks    Module:ImageSubjects fn=searchParks through action=parse,
 *                  the route ImageWizard's park picker uses. action=cargoquery
 *                  would refuse most editors (runcargoqueries).
 *   manufacturers  every article in Category:Manufacturers, read once and
 *                  matched here as the reader types.
 *   titleInfo      whether a title is taken in any common spelling, and
 *                  which "Title (…)" pages already exist.
 */
'use strict';

const cat = require( './article-creator-catalogue.js' );

let mwApi = null;
function api() {
	if ( !mwApi ) { mwApi = new mw.Api(); }
	return mwApi;
}

/** Characters that would break the {{#invoke:}} the query is placed in. */
function safe( str ) {
	return String( str || '' ).replace( /[|{}[\]<>]/g, ' ' ).trim();
}

/**
 * @param {string} query
 * @return {Promise<Array>} [{ page, article?, name?, location?, state?, country?, formerName? }]
 */
function searchParks( query ) {
	const q = safe( query );
	if ( !q ) { return Promise.resolve( [] ); }
	return api().get( {
		action: 'parse',
		text: '{{#invoke:ImageSubjects|api|fn=searchParks|q=' + q + '}}',
		contentmodel: 'wikitext',
		prop: 'text',
		disablelimitreport: true,
		formatversion: 2
	} ).then( function ( res ) {
		const doc = new DOMParser().parseFromString( res.parse.text, 'text/html' );
		const el = doc.querySelector( '.imagesubjects-data' );
		if ( !el ) { throw new Error( 'no data' ); }
		const data = JSON.parse( el.textContent.trim() );
		if ( data.error ) { throw new Error( data.error ); }
		return data.results || [];
	} );
}

let makersPromise = null;

/** @return {Promise<string[]>} manufacturer article titles, A–Z */
function manufacturers() {
	if ( makersPromise ) { return makersPromise; }
	const names = [];
	function page( cont ) {
		return api().get( Object.assign( {
			action: 'query',
			list: 'categorymembers',
			cmtitle: 'Category:Manufacturers',
			cmnamespace: 0,
			cmtype: 'page',
			cmlimit: 'max',
			formatversion: 2
		}, cont || {} ) ).then( function ( res ) {
			( res.query.categorymembers || [] ).forEach( function ( m ) { names.push( m.title ); } );
			// Two pages at most: the category holds about 420.
			if ( res.continue && names.length < 1000 ) { return page( res.continue ); }
			return names;
		} );
	}
	makersPromise = page().catch( function () {
		makersPromise = null;
		return [];
	} );
	return makersPromise;
}

// Disambiguator's page property catches every disambiguation page whatever
// template it uses (the old hand-written {{disambig}} ones too); the template
// is a second check for {{Disambiguation page}}, which lists itself from Cargo.
const DISAMBIG = 'Template:Disambiguation page';
const BAD_TITLE = /[#<>[\]|{}]/;

/**
 * @param {string} title
 * @param {boolean} withSiblings  also list existing "Title (…)" pages
 * @return {Promise<{invalid: boolean, exact: Object|null, siblings: string[]}>}
 *   exact: the first of cat.titleVariants() that exists, as
 *   { title, target, ns, disambig } with `target` after any redirect.
 */
function titleInfo( title, withSiblings ) {
	if ( BAD_TITLE.test( title ) ) {
		return Promise.resolve( { invalid: true, exact: null, siblings: [] } );
	}
	const variants = cat.titleVariants( title );
	const pages = api().get( {
		action: 'query',
		titles: variants.join( '|' ),
		redirects: 1,
		prop: 'pageprops|templates',
		ppprop: 'disambiguation',
		tltemplates: DISAMBIG,
		tllimit: 'max',
		formatversion: 2
	} );
	// allpages is case-sensitive too, so each spelling is its own prefix.
	const siblings = !withSiblings ? Promise.resolve( [] ) : Promise.all( variants.map( function ( v ) {
		return api().get( {
			action: 'query',
			list: 'allpages',
			apprefix: v + ' (',
			apnamespace: 0,
			aplimit: 50,
			formatversion: 2
		} ).then( function ( res ) {
			return ( res.query.allpages || [] ).map( function ( p ) { return p.title; } );
		} );
	} ) ).then( function ( lists ) {
		const seen = {};
		return [].concat.apply( [], lists ).filter( function ( t ) {
			const k = t.toLowerCase();
			if ( seen[ k ] ) { return false; }
			seen[ k ] = true;
			return true;
		} );
	} );

	return Promise.all( [ pages, siblings ] ).then( function ( both ) {
		const q = both[ 0 ].query || {};
		const follow = function ( list, t ) {
			const hit = ( list || [] ).filter( function ( m ) { return m.from === t; } )[ 0 ];
			return hit ? hit.to : t;
		};
		const byTitle = {};
		( q.pages || [] ).forEach( function ( p ) { byTitle[ p.title ] = p; } );
		let exact = null, invalid = false;
		variants.some( function ( v ) {
			const name = follow( q.normalized, v );
			const target = follow( q.redirects, name );
			const p = byTitle[ target ];
			if ( !p ) { return false; }
			if ( p.invalid ) { invalid = true; return true; }
			if ( p.missing ) { return false; }
			exact = {
				title: name,
				target: p.title,
				ns: p.ns,
				disambig: !!( p.pageprops && 'disambiguation' in p.pageprops ) || ( p.templates || [] ).length > 0
			};
			return true;
		} );
		return { invalid: invalid, exact: exact, siblings: both[ 1 ] };
	} );
}

module.exports = { searchParks: searchParks, manufacturers: manufacturers, titleInfo: titleInfo };
