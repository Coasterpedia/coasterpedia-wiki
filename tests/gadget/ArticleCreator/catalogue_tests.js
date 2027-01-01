/*
 * Offline checks for article-creator-catalogue.js: what each answer puts in
 * the edit link, and that every preload's $n count matches what the gadget
 * and the fallback pages send.
 *
 * Run:  node Gadgets/ArticleCreator-harness/catalogue_tests.js
 */
'use strict';
const assert = require( 'assert' );
const fs = require( 'fs' );
const path = require( 'path' );
const cat = require( '../ArticleCreator/article-creator-catalogue.js' );

const REPO = path.resolve( __dirname, '..', '..' );
let passed = 0;
function test( name, fn ) {
	try {
		fn();
		passed++;
	} catch ( e ) {
		console.error( 'FAIL ' + name + '\n  ' + e.message );
		process.exitCode = 1;
	}
}

const cedar = { kind: 'existing', page: 'Cedar Point', location: 'Sandusky', state: 'Ohio', country: 'USA' };
const alton = { kind: 'existing', page: 'Alton Towers', location: 'Alton, Staffordshire, England', state: '', country: 'UK' };

test( 'every option has a preload and a known family', function () {
	cat.KINDS.forEach( function ( k ) {
		( k.options.length ? k.options : [ k.direct ] ).forEach( function ( o ) {
			assert.ok( /^Template:CreateArticle/.test( o.preload ), o.id );
			assert.ok( [ 'attraction', 'product', 'park', 'person', 'none' ].indexOf( o.family ) >= 0, o.id );
		} );
	} );
} );

test( 'a US park fills state and imperial units', function () {
	const opt = cat.target( 'attraction', 'roller' );
	assert.deepStrictEqual( cat.preloadParams( opt, { title: 'Corkscrew (Cedar Point)', park: cedar } ),
		[ 'Corkscrew', '[[Cedar Point]]', 'Sandusky', 'Ohio', 'USA', 'imperial' ] );
} );

test( 'elsewhere: no state, metric', function () {
	const opt = cat.target( 'attraction', 'ride' );
	assert.deepStrictEqual( cat.preloadParams( opt, { title: 'Hex', park: Object.assign( {}, alton, { state: 'Staffordshire' } ) } ),
		[ 'Hex', '[[Alton Towers]]', 'Alton, Staffordshire, England', '', 'UK', 'metric' ] );
} );

const wuhan = { kind: 'existing', page: 'Happy Valley (Wuhan)', location: 'Hongshan, Wuhan, Hubei', country: 'China' };
const kalahari = { kind: 'existing', page: 'Kalahari Spotsylvania County', location: 'Woodford', state: 'Virginia', country: 'USA' };
const slide = cat.target( 'attraction', 'slide' );
const ride = cat.target( 'attraction', 'ride' );

test( 'a bracketed park is piped in the infobox and flattened in the title', function () {
	assert.strictEqual( cat.preloadParams( ride, { title: 'Perfect Storm (Happy Valley Wuhan)', park: wuhan } )[ 1 ],
		'[[Happy Valley (Wuhan)|Happy Valley]]' );
	assert.strictEqual( cat.qualifier( 'Happy Valley (Wuhan)' ), 'Happy Valley Wuhan' );
	assert.strictEqual( cat.linkText( 'Happy Valley (Wuhan)' ), 'Happy Valley' );
	assert.strictEqual( cat.preloadParams( ride, { title: 'X', park: cedar } )[ 1 ], '[[Cedar Point]]' );
} );

test( 'title variants cover the case the wiki is sensitive to', function () {
	assert.deepStrictEqual( cat.titleVariants( 'Water Slide' ), [ 'Water Slide', 'Water slide' ] );
	assert.deepStrictEqual( cat.titleVariants( 'water slide' ), [ 'Water slide', 'Water Slide' ] );
	assert.deepStrictEqual( cat.titleVariants( 'Nemesis' ), [ 'Nemesis' ] );
} );

test( 'judge: an old hand-written disambiguation page (Perfect Storm)', function () {
	const v = cat.judgeTitle( { title: 'Perfect Storm', opt: ride, park: wuhan,
		info: { exact: { title: 'Perfect Storm', target: 'Perfect Storm', ns: 0, disambig: true },
			siblings: [ 'Perfect Storm (Happy Valley Shanghai)', 'Perfect Storm (Happy Valley Shenzhen)' ] } } );
	assert.strictEqual( v.state, 'needsQualifier' );
	assert.strictEqual( v.reason, 'disambig' );
	assert.strictEqual( v.suggestion, 'Perfect Storm (Happy Valley Wuhan)' );
	assert.strictEqual( v.suggestionTaken, false );
} );

test( 'judge: the suggestion already exists (Dawn Breaker)', function () {
	const v = cat.judgeTitle( { title: 'Dawn Breaker', opt: slide, park: kalahari,
		info: { exact: { title: 'Dawn Breaker', target: 'Dawn Breaker', ns: 0, disambig: true },
			siblings: [ 'Dawn Breaker (Kalahari Resort Ohio)', 'Dawn Breaker (Kalahari Spotsylvania County)' ] } } );
	assert.strictEqual( v.state, 'needsQualifier' );
	assert.strictEqual( v.suggestionTaken, true );
	assert.strictEqual( v.yearExample, 'Dawn Breaker (Kalahari Spotsylvania County; opened …)' );
} );

test( 'judge: no bare page, but bracketed siblings (Blue Water Slide)', function () {
	const v = cat.judgeTitle( { title: 'Blue Water Slide', opt: slide, park: kalahari,
		info: { exact: null, siblings: [ 'Blue Water Slide (Splashworld)', 'Blue Water Slide (Spreewelten)' ] } } );
	assert.strictEqual( v.state, 'needsQualifier' );
	assert.strictEqual( v.reason, 'siblings' );
	assert.strictEqual( v.count, 2 );
	assert.strictEqual( v.suggestion, 'Blue Water Slide (Kalahari Spotsylvania County)' );
} );

test( 'judge: another spelling redirects out of the articles (Water slide)', function () {
	const v = cat.judgeTitle( { title: 'Water Slide', opt: slide, park: kalahari,
		info: { exact: { title: 'Water slide', target: 'Coasterpedia:Guide to water slides', ns: 4, disambig: false },
			siblings: [ 'Water Slide (Alaskaland)' ] } } );
	assert.strictEqual( v.state, 'needsQualifier' );
	assert.strictEqual( v.reason, 'exists' );
	assert.strictEqual( v.exact, 'Water slide' );
} );

test( 'judge: an article, then the same title with brackets', function () {
	let v = cat.judgeTitle( { title: 'Nemesis', opt: ride, park: cedar,
		info: { exact: { title: 'Nemesis', target: 'Nemesis', ns: 0, disambig: false }, siblings: [] } } );
	assert.strictEqual( v.state, 'taken' );
	assert.strictEqual( v.open, 'Nemesis' );
	assert.strictEqual( v.suggestion, 'Nemesis (Cedar Point)' );
	v = cat.judgeTitle( { title: 'Dawn Breaker (Kalahari Spotsylvania County)', opt: slide, park: kalahari,
		info: { exact: { title: 'Dawn Breaker (Kalahari Spotsylvania County)', target: 'Dawn Breaker (Kalahari Spotsylvania County)', ns: 0, disambig: false }, siblings: [] } } );
	assert.strictEqual( v.state, 'taken' );
	assert.strictEqual( v.suggestion, '' );
	assert.strictEqual( v.yearExample, 'Dawn Breaker (Kalahari Spotsylvania County; opened …)' );
} );

test( 'judge: free, and bracketed titles ignore siblings', function () {
	assert.strictEqual( cat.judgeTitle( { title: 'Brand New', opt: slide, park: kalahari, info: { exact: null, siblings: [] } } ).state, 'free' );
	assert.strictEqual( cat.judgeTitle( { title: 'Blue Water Slide (New Park)', opt: slide, park: kalahari,
		info: { exact: null, siblings: [ 'Blue Water Slide (New Park) (x)' ] } } ).state, 'free' );
	assert.strictEqual( cat.judgeTitle( { title: 'A', opt: slide, park: null, info: { invalid: true } } ).state, 'invalid' );
} );

test( 'travelling and standalone follow Module:Travelling', function () {
	const opt = cat.target( 'attraction', 'ride' );
	assert.deepStrictEqual( cat.preloadParams( opt, { title: 'Miami', park: { kind: 'travelling' } } ),
		[ 'Miami', '', 'Travelling', '', '', 'metric' ] );
	assert.deepStrictEqual( cat.preloadParams( opt, { title: 'Ferris', park: { kind: 'standalone' } } ),
		[ 'Ferris', 'Standalone', '', '', '', 'metric' ] );
} );

test( 'a typed park with no article is linked, so it counts as a park', function () {
	const opt = cat.target( 'attraction', 'slide' );
	assert.strictEqual( cat.preloadParams( opt, { title: 'Twister', park: { kind: 'custom', page: 'Aqua World' } } )[ 1 ], '[[Aqua World]]' );
} );

test( 'product title and params', function () {
	assert.strictEqual( cat.productTitle( 'Junior Coaster', 'Vekoma' ), 'Junior Coaster (Vekoma product)' );
	assert.strictEqual( cat.productTitle( 'Junior Coaster', '' ), '' );
	const opt = cat.target( 'product', 'coaster' );
	assert.deepStrictEqual( cat.preloadParams( opt, { title: 'Junior Coaster (Vekoma product)', maker: 'Vekoma' } ),
		[ 'Junior Coaster', 'Vekoma' ] );
} );

test( 'sizes choose the variants preload', function () {
	const opt = cat.target( 'product', 'ride' );
	assert.strictEqual( cat.editQuery( opt, { title: 'X (Y product)', maker: 'Y', sizes: 'one' } ).preload, 'Template:CreateArticleRideProduct' );
	assert.strictEqual( cat.editQuery( opt, { title: 'X (Y product)', maker: 'Y', sizes: 'several' } ).preload, 'Template:CreateArticleRideProductVariants' );
} );

test( 'edit query: VisualEditor by default, summary kept', function () {
	const q = cat.editQuery( cat.target( 'park', 'water' ), { title: 'Aqua World' } );
	assert.strictEqual( q.veaction, 'edit' );
	assert.deepStrictEqual( q.preloadparams, [ 'Aqua World' ] );
	assert.strictEqual( q.summary, 'Created with Article Creator' );
	assert.strictEqual( cat.editQuery( cat.target( 'park', 'water' ), { title: 'A' }, 'source' ).action, 'edit' );
} );

test( 'query string keeps empty values and the [] form', function () {
	const opt = cat.target( 'attraction', 'ride' );
	const qs = cat.queryString( cat.editQuery( opt, { title: 'Miami Trip', park: { kind: 'travelling' } } ) );
	assert.strictEqual( qs, 'veaction=edit&preload=Template%3ACreateArticleRide' +
		'&preloadparams%5B%5D=Miami%20Trip&preloadparams%5B%5D=&preloadparams%5B%5D=Travelling' +
		'&preloadparams%5B%5D=&preloadparams%5B%5D=&preloadparams%5B%5D=metric' +
		'&summary=Created%20with%20Article%20Creator' );
	assert.strictEqual( new URLSearchParams( qs ).getAll( 'preloadparams[]' ).length, 6 );
} );

test( 'no placeholders, no preloadparams', function () {
	const q = cat.editQuery( cat.target( 'other' ), { title: 'Ride safety' } );
	assert.strictEqual( q.preloadparams, undefined );
	assert.strictEqual( cat.editQuery( cat.target( 'people', 'manufacturer' ), { title: 'Acme' } ).preloadparams, undefined );
} );

test( 'pipes never reach a value', function () {
	assert.strictEqual( cat.preloadParams( cat.target( 'people', 'person' ), { title: 'A|B' } )[ 0 ], 'AB' );
} );

test( 'prefill rows', function () {
	assert.deepStrictEqual( cat.prefillRows( cedar ).map( function ( r ) { return r.label; } ),
		[ 'Park', 'Location', 'State', 'Country', 'Units' ] );
	assert.deepStrictEqual( cat.prefillRows( alton ).map( function ( r ) { return r.label; } ),
		[ 'Park', 'Location', 'Country', 'Units' ] );
} );

test( 'rankByName: prefix first, then contains, A–Z', function () {
	assert.deepStrictEqual( cat.rankByName( [ 'Zamperla', 'Mack Rides', 'Maurer Rides', 'Zierer' ], 'ri' ),
		[ 'Mack Rides', 'Maurer Rides' ] );
	assert.deepStrictEqual( cat.rankByName( [ 'Zamperla', 'Mack Rides', 'Zierer' ], 'z' ), [ 'Zamperla', 'Zierer' ] );
} );

// Each preload carries exactly the placeholders its family sends, and each
// fallback page sends that many values: one short and the editor shows "$n".
const FAMILY_COUNT = { attraction: 6, product: 2, park: 1, person: 1, none: 0 };
const preloads = {};
cat.KINDS.forEach( function ( k ) {
	( k.options.length ? k.options : [ k.direct ] ).forEach( function ( o ) {
		preloads[ o.preload ] = FAMILY_COUNT[ o.family ];
		if ( o.preloadSizes ) { preloads[ o.preloadSizes ] = FAMILY_COUNT[ o.family ]; }
	} );
} );

test( 'each preload has $1…$n for its family, and nothing past it', function () {
	Object.keys( preloads ).forEach( function ( t ) {
		const file = path.join( REPO, 'Templates', t.replace( /^Template:/, '' ) + '.wikitext' );
		if ( !fs.existsSync( file ) ) {
			assert.strictEqual( preloads[ t ], 0, t + ' has placeholders but no local copy' );
			return;
		}
		const src = fs.readFileSync( file, 'utf8' );
		const found = ( src.match( /\$\d/g ) || [] ).map( function ( s ) { return +s.slice( 1 ); } );
		const max = found.length ? Math.max.apply( null, found ) : 0;
		assert.strictEqual( max, preloads[ t ], t );
		for ( let i = 1; i <= preloads[ t ]; i++ ) {
			assert.ok( found.indexOf( i ) >= 0, t + ' is missing $' + i );
		}
	} );
} );

test( 'each fallback InputBox sends as many values as its preload takes', function () {
	const dir = path.join( REPO, 'Pages' );
	fs.readdirSync( dir ).filter( function ( f ) { return /^Coasterpedia-(CreateArticle|Article Creator)/.test( f ); } )
		.forEach( function ( f ) {
			const src = fs.readFileSync( path.join( dir, f ), 'utf8' );
			const re = /<inputbox>([\s\S]*?)<\/inputbox>/g;
			let m;
			while ( ( m = re.exec( src ) ) ) {
				const preload = /preload=(.+)/.exec( m[ 1 ] )[ 1 ].trim();
				const sent = ( m[ 1 ].match( /preloadparams\[\]=/g ) || [] ).length;
				assert.ok( preload in preloads, f + ': unknown preload ' + preload );
				assert.strictEqual( sent, preloads[ preload ], f + ' → ' + preload );
			}
		} );
} );

console.log( passed + ' passed' + ( process.exitCode ? ', some failed' : ', 0 failed' ) );
