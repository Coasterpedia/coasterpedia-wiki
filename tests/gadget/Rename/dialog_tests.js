/*
 * Offline checks for rename-dialog.vue's setup(), run end to end against
 * fake-wiki.js (Sydney Action Park the day after the park itself moved).
 *
 * Run:  node Gadgets/Rename-harness/dialog_tests.js
 *
 * Needs the Vue SFC parser, which lives in the ImageWizard harness's
 * node_modules (npm install there once — see its README). The new names are
 * made up.
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );
const fs = require( 'fs' );
const Module = require( 'module' );

const REPO = path.resolve( __dirname, '..' );
const resolve = Module._resolveFilename;
Module._resolveFilename = function ( request, parent, ...rest ) {
	if ( request === './relocate-wikitext.js' ) { return path.join( REPO, 'Relocate', 'relocate-wikitext.js' ); }
	return resolve.call( this, request, parent, ...rest );
};
const HARNESS = path.join( REPO, 'ImageWizard-harness', 'node_modules' );
const { parse } = require( path.join( HARNESS, '@vue/compiler-sfc' ) );
const vue = require( path.join( HARNESS, 'vue' ) );
const wt = require( '../Rename/rename-wikitext.js' );
const makeFakeWiki = require( './fake-wiki.js' );

// The dialog pauses 3s for the wiki's job queue before its last check. The fake
// wiki has no queue, so only that pause is cut short.
const realTimeout = setTimeout;
global.setTimeout = ( fn, ms, ...a ) => realTimeout( fn, ms === 3000 ? 30 : ms, ...a );

global.window = { location: { reload() {}, href: '' } };

const fixtures = {};
makeFakeWiki.SLIDES.concat( [ makeFakeWiki.PARK, makeFakeWiki.OLD_PARK ] ).forEach( ( t ) => {
	fixtures[ t ] = fs.readFileSync( path.join( __dirname, 'fixtures', makeFakeWiki.fileName( t ) ), 'utf8' );
} );

const script = parse( fs.readFileSync( path.join( REPO, 'Rename', 'rename-dialog.vue' ), 'utf8' ) ).descriptor.script.content;

function boot( opts ) {
	const wiki = makeFakeWiki( wt, ( opts && opts.fixtures ) || fixtures, opts );
	global.mw = wiki.mw;
	const mod = { exports: {} };
	new Function( 'require', 'module', 'exports', script )(
		( n ) => n === 'vue' ? vue : n === '@wikimedia/codex' ? {} : wt, mod, mod.exports );
	return { wiki, s: mod.exports.setup() };
}

const tick = ( ms = 30 ) => new Promise( ( r ) => setTimeout( r, ms ) );
async function until( fn, ms = 8000 ) {
	const end = Date.now() + ms;
	while ( !fn() ) {
		if ( Date.now() > end ) { throw new Error( 'timed out' ); }
		await tick();
	}
}

const row = ( s, title ) => s.rows.value.find( ( r ) => r.title === title );

async function openPark( opts ) {
	const b = boot( opts );
	b.s.open( { page: 'Sydney Action Park', kind: 'park' } );
	await until( () => !b.s.loading.value );
	return b;
}

// The park before its move, with Whirlwind closed, so one slide shows what a
// closed attraction keeps.
async function openOldPark( opts ) {
	const f = Object.assign( {}, fixtures );
	f[ 'Whirlwind (Raging Waters Sydney)' ] = f[ 'Whirlwind (Raging Waters Sydney)' ]
		.replace( /\|status(\s*)= operating/, '|status$1= removed' );
	const b = boot( Object.assign( { before: true, fixtures: f }, opts ) );
	b.s.open( { page: 'Raging Waters Sydney', kind: 'park' } );
	await until( () => !b.s.loading.value );
	return b;
}

async function nameThePark( s ) {
	s.parkRow.value.newName = 'Sydney Action Park';
	s.shared.date = '26 September 2026';
	s.shared.parkReason = 'after its sale to the Eddy Group';
	await until( () => s.rowTitle( s.parkRow.value ) !== undefined &&
		s.requalified.value.every( ( r ) => s.rowTitle( s.parkRow.value ) && r ) , 3000 );
	await tick( 400 );
}

const QUALIFIED = [ 'Aqua Tube', 'Bombora', 'Half Pipe', 'Junior Slides', 'Riptide', 'Tantrum', 'Tropical Cyclone', 'Typhoon' ];

// Three of the fifteen, one of them onto a taken name.
async function nameThree( s ) {
	row( s, 'Aqua Tube (Raging Waters Sydney)' ).newName = 'Spiral Tube';
	row( s, 'Typhoon (Raging Waters Sydney)' ).newName = 'Tornado';
	row( s, 'Breakers' ).newName = 'Breakers Rapids';
	s.shared.date = '26 September 2026';
	s.shared.reason = 'as part of the park’s rebrand';
	await until( () => s.named.value.every( ( r ) => s.rowTitle( r ) !== undefined ), 3000 );
}

// Heinz Fähtz, its four products, five of its rides and its categories as
// saved 2026-11-28, wound back to the "Heinz Fahtz" spelling it had until
// 12 November 2026.
const MAKER_FILES = [ 'Heinz Fähtz', 'Condor (Heinz Fähtz product)', 'Musik Express (Heinz Fähtz product)',
	'Round-Up (Heinz Fähtz product)', 'Twister (Heinz Fähtz product)', 'Blue Hawaii', 'Huracan (Heide Park)',
	'Silver Bullet (Six Flags Darien Lake)', 'Tai-Fun', 'Airgate (Fischer & Soehne)', 'Category:Heinz Fähtz',
	'Category:Rides manufactured by Heinz Fähtz', 'Category:Heinz Fähtz rides by product',
	'Category:Twister (Heinz Fähtz product)', 'Category:Condor (Heinz Fähtz product)',
	'Category:Round-Up (Heinz Fähtz product)', 'Category:Musik Express (Heinz Fähtz product)' ];

function makerFixtures() {
	const f = Object.assign( {}, fixtures );
	MAKER_FILES.forEach( ( t ) => {
		const file = t.replace( /:/g, '--' ).replace( / /g, '_' ) + '.wikitext';
		f[ t.replace( /Fähtz/g, 'Fahtz' ) ] = fs.readFileSync( path.join( __dirname, 'fixtures', file ), 'utf8' ).replace( /Fähtz/g, 'Fahtz' );
	} );
	return f;
}

async function openMaker( opts ) {
	const b = boot( Object.assign( { fixtures: makerFixtures() }, opts ) );
	b.s.open( { page: 'Heinz Fahtz', kind: 'manufacturer' } );
	await until( () => !b.s.loading.value );
	await until( () => b.s.purgeTitles.value.indexOf( 'Blue Hawaii' ) !== -1, 3000 );
	return b;
}

// Nautilus as it was until 8 September 2026, with a category and a slide.
function nautliusFixtures() {
	const f = Object.assign( {}, fixtures );
	f[ 'Nautlius (WhiteWater West product)' ] = fs.readFileSync( path.join( __dirname, 'fixtures',
		'Nautilus_(WhiteWater_West_product).wikitext' ), 'utf8' ).replace( /Nautilus/g, 'Nautlius' );
	f[ 'WhiteWater West' ] = '{{Infobox manufacturer\n|name = WhiteWater West\n}}\n\'\'\'WhiteWater West\'\'\' is a Canadian manufacturer.\n';
	f[ 'Category:Nautlius (WhiteWater West product)' ] =
		'{{product category|type=water slide|manufacturer=WhiteWater West|article=Nautlius (WhiteWater West product)}}';
	f[ 'Spin Out' ] = '{{Infobox water slide\n|name = Spin Out\n|park = [[Elsewhere]]\n|manufacturer = [[WhiteWater West]]\n' +
		'|product = [[Nautlius (WhiteWater West product)|Nautlius]]\n}}\n\'\'\'Spin Out\'\'\' is a [[Nautlius (WhiteWater West product)|Nautlius]].\n' +
		'[[Category:Nautlius (WhiteWater West product)]]\n';
	f[ 'Kite Flyer' ] = '{{Infobox ride product\n|name = Kite Flyer\n|manufacturer = [[WhiteWater West]]\n}}\n\'\'\'Kite Flyer\'\'\' is a ride.\n';
	return f;
}

async function openProduct( title ) {
	const b = boot( { fixtures: nautliusFixtures() } );
	b.s.open( { page: title, kind: 'product' } );
	await until( () => !b.s.loading.value );
	return b;
}

let passed = 0;
async function test( name, fn ) {
	try {
		await fn();
		passed++;
		console.log( 'ok   ' + name );
	} catch ( e ) {
		console.error( 'FAIL ' + name + '\n     ' + e.stack.split( '\n' ).slice( 0, 4 ).join( '\n     ' ) );
		process.exitCode = 1;
	}
}

( async () => {
	await test( 'a park lists every slide Cargo has there, under the park’s old title too, A–Z by name', async () => {
		const { s } = await openPark();
		assert.strictEqual( s.fatal.value, '' );
		assert.deepStrictEqual( s.park.value.titles.slice().sort(), [ 'Raging Waters Sydney', 'Sydney Action Park', 'Wet\'n\'Wild Sydney' ] );
		assert.strictEqual( s.rows.value.length, 15 );
		assert.deepStrictEqual( s.rows.value.slice( 0, 4 ).map( ( r ) => r.name ), [ '360 Rush', 'Aqua Tube', 'Bombora', 'The Breakers' ], s.rows.value.map( ( r ) => r.name ).join( ', ' ) );
		assert.ok( s.rows.value.some( ( r ) => r.name === 'The Breakers' ) );
		assert.strictEqual( s.primaryAction.value.disabled, true, 'nothing named yet' );
	} );

	await test( 'titles: bare when free, "(Sydney Action Park)" when taken; the park option appears', async () => {
		const { s } = await openPark();
		await nameThree( s );
		assert.strictEqual( s.rowTitle( row( s, 'Aqua Tube (Raging Waters Sydney)' ) ), 'Spiral Tube' );
		assert.strictEqual( s.rowTitle( row( s, 'Typhoon (Raging Waters Sydney)' ) ), 'Tornado (Sydney Action Park)' );
		assert.strictEqual( s.titleLine( row( s, 'Typhoon (Raging Waters Sydney)' ) ),
			'Moves to Tornado (Sydney Action Park), since Tornado is taken.' );
		assert.deepStrictEqual( s.oldParkTitles.value, [ 'Raging Waters Sydney' ] );
		assert.ok( s.sentencePreview.value.indexOf( 'On 26 September 2026, Aqua Tube was renamed Spiral Tube as part of' ) === 0,
			s.sentencePreview.value );
		assert.strictEqual( s.primaryAction.value.label, 'Review 3 renames' );
		assert.strictEqual( s.primaryAction.value.disabled, false );
	} );

	await test( 'problems hold it back: no date, two onto one title, a typed title that’s taken', async () => {
		const { s } = await openPark();
		await nameThree( s );
		s.shared.date = 'soon';
		assert.strictEqual( s.dateProblem.value, 'Give a year, such as 2026.' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
		s.shared.date = '2026';
		row( s, 'Breakers' ).newName = 'Spiral Tube';
		assert.strictEqual( s.rowProblem( row( s, 'Breakers' ) ), 'Aqua Tube would move to the same title.' );
		row( s, 'Breakers' ).newName = 'Breakers Rapids';
		const b = row( s, 'Breakers' );
		s.editTitle( b );
		b.newTitle = 'Cyclone';
		await until( () => s.rowProblem( b ) !== '', 2000 );
		assert.strictEqual( s.rowProblem( b ), 'A page called Cyclone already exists.' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
	} );

	await test( 'the review shows each change before anything is saved', async () => {
		const { s, wiki } = await openPark();
		await nameThree( s );
		s.onPrimary();
		assert.strictEqual( s.stage.value, 'review' );
		assert.strictEqual( s.plans.value.length, 3 );
		const aqua = s.plans.value.find( ( p ) => p.row.title === 'Aqua Tube (Raging Waters Sydney)' );
		assert.deepStrictEqual( aqua.result.names, [ 'name1From = 2013', 'name1To = 2026', 'name2 = Spiral Tube',
			'name2From = 2026', 'name2To = present' ] );
		assert.strictEqual( aqua.result.park, true );
		assert.strictEqual( s.parkPlan.value.changes.length, 3 );
		assert.strictEqual( s.parkPlan.value.resorted, true );
		assert.ok( s.purgeTitles.value.indexOf( 'Spiral Tube' ) !== -1 && s.purgeTitles.value.indexOf( 'T5' ) !== -1 );
		assert.ok( s.purgeTitles.value.indexOf( 'Aqua Tube (Raging Waters Sydney)' ) === -1 );
		assert.ok( !wiki.log.some( ( l ) => l.edit || ( l.post && l.post.action !== 'purge' ) ), 'nothing saved' );
		assert.strictEqual( s.primaryAction.value.label, 'Rename 3' );
		s.onDefault();
		assert.strictEqual( s.stage.value, 'names' );
	} );

	await test( 'the full run: three moves with redirects, three articles, the park table, purge, leftovers', async () => {
		const { s, wiki } = await openPark();
		await nameThree( s );
		s.onPrimary();
		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		const P = wiki.pages;

		const moves = wiki.log.filter( ( l ) => l.post && l.post.action === 'move' ).map( ( l ) => l.post );
		assert.deepStrictEqual( moves.map( ( m ) => m.from + ' → ' + m.to ), [
			'Aqua Tube (Raging Waters Sydney) → Spiral Tube', 'Breakers → Breakers Rapids',
			'Typhoon (Raging Waters Sydney) → Tornado (Sydney Action Park)' ] );
		assert.ok( moves.every( ( m ) => m.noredirect === undefined && m.movetalk === 1 ) );
		assert.strictEqual( P[ 'Aqua Tube (Raging Waters Sydney)' ].text, '#REDIRECT [[Spiral Tube]]' );

		const spiral = P[ 'Spiral Tube' ].text;
		assert.ok( spiral.indexOf( '|name2        = Spiral Tube\n' ) !== -1 );
		assert.ok( spiral.indexOf( "'''Spiral Tube''' (formerly '''Aqua Tube''') is a" ) !== -1 );
		assert.ok( spiral.indexOf( 'located at [[Sydney Action Park]] in Prospect' ) !== -1 );
		assert.ok( spiral.indexOf( 'On 26 September 2026, Aqua Tube was renamed Spiral Tube as part of the park’s rebrand.' ) !== -1 );
		assert.ok( P[ 'Breakers Rapids' ].text.indexOf( 'The Breakers were renamed Breakers Rapids' ) !== -1 );

		const park = P[ 'Sydney Action Park' ].text;
		assert.ok( park.indexOf( '|[[Tornado (Sydney Action Park)|Tornado]]\n' ) !== -1 );
		assert.ok( park.indexOf( '|[[Breakers Rapids]]\n' ) !== -1 );
		assert.ok( park.indexOf( '| [[Spiral Tube]]\n' ) !== -1 );
		const parkEdit = wiki.log.find( ( l ) => l.edit === 'Sydney Action Park' ).params;
		assert.strictEqual( parkEdit.summary, 'New names in the tables: Aqua Tube → Spiral Tube, The Breakers → Breakers Rapids, ' +
			'Typhoon → Tornado, with Rename' );

		const purged = wiki.log.filter( ( l ) => l.post && l.post.action === 'purge' );
		assert.ok( purged.every( ( l ) => l.post.forcelinkupdate === 1 ) );
		const all = purged.map( ( l ) => l.post.titles.split( '|' ) ).flat();
		assert.strictEqual( all.length, 16, 'the park and its fifteen slides' );
		assert.ok( all.indexOf( 'Tornado (Sydney Action Park)' ) !== -1 && all.indexOf( 'Typhoon (Raging Waters Sydney)' ) === -1 );

		// The siblings' prose still names the old titles: listed, not changed
		// until the person asks.
		const left = s.leftover.value.map( ( l ) => l.title );
		assert.deepStrictEqual( left, [ 'Breakers Rapids', 'Half Pipe (Raging Waters Sydney)', 'Spiral Tube',
			'Tornado (Sydney Action Park)', 'Tropical Cyclone (Raging Waters Sydney)' ] );
		assert.deepStrictEqual( s.leftover.value.find( ( l ) => l.title === 'Spiral Tube' ).changes.map( ( c ) => c.before + ' → ' + c.after ), [
			'[[Typhoon (Raging Waters Sydney)|Typhoon]] → [[Tornado (Sydney Action Park)|Tornado]]',
			'[[Breakers]] → [[Breakers Rapids]]'
		] );
		assert.ok( P[ 'Spiral Tube' ].text.indexOf( 'shares a slide tower with [[Typhoon (Raging Waters Sydney)|Typhoon]]' ) !== -1 );
		const edits = wiki.log.filter( ( l ) => l.edit ).length;
		await s.relabelPages( [ s.leftover.value.find( ( l ) => l.title === 'Spiral Tube' ) ] );
		assert.strictEqual( wiki.log.filter( ( l ) => l.edit ).length, edits + 1 );
		assert.ok( P[ 'Spiral Tube' ].text.indexOf( 'shares a slide tower with [[Tornado (Sydney Action Park)|Tornado]], ' +
			'[[Half Pipe (Raging Waters Sydney)|Half Pipe]], [[Breakers Rapids]], and' ) !== -1 );
		assert.strictEqual( s.leftover.value.find( ( l ) => l.title === 'Spiral Tube' ).state, 'done' );
		assert.strictEqual( wiki.log.filter( ( l ) => l.edit ).pop().params.minor, true );
		assert.strictEqual( s.failed.value, 0 );
		assert.strictEqual( s.steps.check, 'warn' );
	} );

	await test( 'a failed move leaves that slide, and its table row, as they were', async () => {
		const { s, wiki } = await openPark( { failMove: 'Breakers' } );
		await nameThree( s );
		s.onPrimary();
		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		const b = s.plans.value.find( ( p ) => p.row.title === 'Breakers' );
		assert.strictEqual( b.row.state, 'failed' );
		assert.strictEqual( b.row.error, 'Couldn’t move it: The page is move-protected.' );
		assert.ok( wiki.pages.Breakers.text.indexOf( '{{Infobox water slide' ) === 0 );
		assert.ok( wiki.pages[ 'Sydney Action Park' ].text.indexOf( '|[[Breakers]]\n' ) !== -1 );
		assert.ok( wiki.pages[ 'Sydney Action Park' ].text.indexOf( '| [[Spiral Tube]]\n' ) !== -1 );
		assert.strictEqual( s.failed.value, 1 );
	} );

	await test( 'from an article: one row, the park found through its redirect', async () => {
		const { s, wiki } = boot();
		s.open( { page: 'T5', kind: 'attraction' } );
		await until( () => !s.loading.value );
		assert.strictEqual( s.rows.value.length, 1 );
		assert.strictEqual( s.park.value.page, 'Sydney Action Park' );
		const t5 = s.rows.value[ 0 ];
		t5.newName = 'Twister Tower';
		s.shared.date = '2026';
		s.shared.sentence = false;
		await until( () => s.rowTitle( t5 ) !== undefined );
		assert.deepStrictEqual( s.oldParkTitles.value, [ 'Raging Waters Sydney' ] );
		s.onPrimary();
		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		assert.ok( wiki.pages[ 'Twister Tower' ].text.indexOf( '|park         = [[Sydney Action Park]]' ) !== -1 );
		assert.ok( wiki.pages[ 'Twister Tower' ].text.indexOf( 'renamed' ) === -1, 'no sentence, as asked' );
		assert.ok( wiki.pages[ 'Sydney Action Park' ].text.indexOf( '|[[Twister Tower]]\n' ) !== -1 );
		assert.strictEqual( s.primaryAction.value.label, 'Go to Twister Tower' );
		// The other fourteen are refreshed too: their navplates list it.
		const all = wiki.log.filter( ( l ) => l.post && l.post.action === 'purge' ).map( ( l ) => l.post.titles.split( '|' ) ).flat();
		assert.strictEqual( all.length, 16, all.join( ', ' ) );
		assert.ok( all.indexOf( 'Twister Tower' ) !== -1 && all.indexOf( 'T5' ) === -1 );
	} );

	// ── the park itself ────────────────────────────────────────────────

	await test( 'a park page offers the park’s own name, above its attractions', async () => {
		const { s } = await openOldPark();
		assert.strictEqual( s.parkRow.value.name, 'Raging Waters Sydney' );
		assert.strictEqual( s.parkRow.value.blocked, '' );
		assert.strictEqual( s.rows.value.length, 15 );
		await until( () => s.parkCategory.value !== '', 2000 );
		assert.strictEqual( s.parkCategory.value, 'Category:Raging Waters Sydney' );
		await nameThePark( s );
		assert.strictEqual( s.rowTitle( s.parkRow.value ), 'Sydney Action Park' );
		assert.strictEqual( s.titleLine( s.parkRow.value ), 'Moves to Sydney Action Park.' );
		assert.deepStrictEqual( s.requalified.value.map( ( r ) => r.name ), QUALIFIED, 'Whirlwind is closed, so it keeps its title' );
		assert.ok( s.parkSentencePreview.value.indexOf( 'On 26 September 2026, Raging Waters Sydney was renamed Sydney Action Park after its sale to the Eddy Group.' ) === 0 );
		assert.strictEqual( s.primaryAction.value.label, 'Review' );
		assert.strictEqual( s.primaryAction.value.disabled, false );
	} );

	await test( 'a renamed slide’s "(Park)" title uses the park’s new name', async () => {
		const { s } = await openOldPark();
		await nameThePark( s );
		const typhoon = row( s, 'Typhoon (Raging Waters Sydney)' );
		typhoon.newName = 'Tornado';
		await until( () => s.rowTitle( typhoon ) !== undefined, 2000 );
		assert.strictEqual( s.rowTitle( typhoon ), 'Tornado (Sydney Action Park)' );
		assert.strictEqual( s.primaryAction.value.label, 'Review 2 renames' );
	} );

	await test( 'a park title that’s taken holds it back', async () => {
		const { s } = await openOldPark( { taken: [ 'Sydney Action Park' ] } );
		s.parkRow.value.newName = 'Sydney Action Park';
		s.shared.date = '2026';
		await until( () => s.rowProblem( s.parkRow.value ) !== '', 2000 );
		assert.strictEqual( s.rowProblem( s.parkRow.value ), 'Sydney Action Park is taken. Change the title.' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
	} );

	await test( 'the review: the park’s move and edit, the slides that follow it, the pages to refresh', async () => {
		const { s, wiki } = await openOldPark();
		await nameThePark( s );
		s.onPrimary();
		assert.strictEqual( s.stage.value, 'review' );
		assert.strictEqual( s.parkMove.value.to, 'Sydney Action Park' );
		assert.strictEqual( s.renameCount.value, 1 );
		assert.deepStrictEqual( s.parkPlan.value.rename.names, [ 'name2To = 2026', 'name3 = Sydney Action Park',
			'name3From = 2026', 'name3To = present', 'name = Sydney Action Park' ] );
		assert.strictEqual( s.relinkPlans.value.length, 14, 'every slide but the closed one' );
		assert.ok( !s.relinkPlans.value.some( ( p ) => p.row.title === 'Whirlwind (Raging Waters Sydney)' ) );
		const bombora = s.relinkPlans.value.find( ( p ) => p.row.title === 'Bombora (Raging Waters Sydney)' );
		assert.strictEqual( s.relinkText( bombora ), 'moves to Bombora (Sydney Action Park), and the infobox and first line link the park' );
		assert.strictEqual( s.relinkText( s.relinkPlans.value.find( ( p ) => p.row.title === 'T5' ) ),
			'the infobox and first line link the park' );
		assert.strictEqual( s.parkPlan.value.changes.length, 8, 'the eight titles that name the park' );
		const purge = s.purgeTitles.value;
		assert.ok( purge.indexOf( 'Sydney Action Park' ) !== -1 && purge.indexOf( 'Raging Waters Sydney' ) === -1 );
		assert.ok( purge.indexOf( 'Bombora (Sydney Action Park)' ) !== -1 && purge.indexOf( 'Australia' ) !== -1 );
		assert.ok( purge.indexOf( 'Template:Parques Reunidos' ) === -1 && !purge.some( ( t ) => /^File:/.test( t ) ) );
		assert.strictEqual( s.primaryAction.value.label, 'Rename' );
		assert.ok( !wiki.log.some( ( l ) => l.edit || ( l.post && l.post.action !== 'purge' ) ), 'nothing saved' );
	} );

	await test( 'the full run: the park moves first, then its slides follow; closed ones stay as they were', async () => {
		const { s, wiki } = await openOldPark();
		await nameThePark( s );
		row( s, 'Aqua Tube (Raging Waters Sydney)' ).newName = 'Spiral Tube';
		s.shared.reason = 'as part of the park’s rebrand';
		await until( () => s.rowTitle( row( s, 'Aqua Tube (Raging Waters Sydney)' ) ) !== undefined, 2000 );
		s.onPrimary();
		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		const P = wiki.pages;

		const moves = wiki.log.filter( ( l ) => l.post && l.post.action === 'move' ).map( ( l ) => l.post );
		assert.strictEqual( moves[ 0 ].from + ' → ' + moves[ 0 ].to, 'Raging Waters Sydney → Sydney Action Park' );
		assert.strictEqual( moves[ 0 ].reason, 'Renamed Raging Waters Sydney to Sydney Action Park, with Rename' );
		assert.strictEqual( moves[ 1 ].from + ' → ' + moves[ 1 ].to, 'Aqua Tube (Raging Waters Sydney) → Spiral Tube' );
		assert.strictEqual( moves.length, 1 + 1 + 7, 'the park, Aqua Tube, and the seven other titles that name the park' );
		assert.ok( moves.some( ( m ) => m.to === 'Bombora (Sydney Action Park)' && m.reason === 'The park is now Sydney Action Park, with Rename' ) );
		assert.strictEqual( P[ 'Raging Waters Sydney' ].text, '#REDIRECT [[Sydney Action Park]]' );

		const park = P[ 'Sydney Action Park' ].text;
		assert.ok( park.indexOf( '|name3        = Sydney Action Park\n' ) !== -1 );
		assert.ok( park.indexOf( "'''Sydney Action Park''' (formerly '''Raging Waters Sydney''') is a water park" ) !== -1 );
		assert.ok( park.indexOf( 'Raging Waters Sydney was renamed Sydney Action Park after its sale to the Eddy Group.' ) !== -1 );
		assert.ok( park.indexOf( '| [[Spiral Tube]]\n' ) !== -1 );
		assert.ok( park.indexOf( '| [[Bombora (Sydney Action Park)|Bombora]]\n' ) !== -1 );
		assert.ok( park.indexOf( '|[[Whirlwind (Raging Waters Sydney)|Whirlwind]]\n' ) !== -1 );
		const parkEdits = wiki.log.filter( ( l ) => l.edit === 'Sydney Action Park' );
		assert.strictEqual( parkEdits.length, 1, 'one edit to the park page' );
		assert.strictEqual( parkEdits[ 0 ].params.summary,
			'Renamed Raging Waters Sydney to Sydney Action Park; new names in the tables: Aqua Tube → Spiral Tube, with Rename' );

		assert.ok( P[ 'Spiral Tube' ].text.indexOf( '|park         = [[Sydney Action Park]]' ) !== -1 );
		const bombora = P[ 'Bombora (Sydney Action Park)' ].text;
		assert.ok( bombora.indexOf( '|park         = [[Sydney Action Park]]' ) !== -1 );
		assert.ok( bombora.indexOf( 'water slide located at [[Sydney Action Park]] in Prospect' ) !== -1 );
		assert.ok( P.T5.text.indexOf( '|park         = [[Sydney Action Park]]' ) !== -1 );
		assert.strictEqual( wiki.log.find( ( l ) => l.edit === 'T5' ).params.summary, 'The park is now Sydney Action Park, with Rename' );
		const whirl = P[ 'Whirlwind (Raging Waters Sydney)' ].text;
		assert.ok( whirl.indexOf( '|park         = [[Raging Waters Sydney]]' ) !== -1, 'a closed slide keeps its link' );
		assert.ok( !wiki.log.some( ( l ) => l.edit === 'Whirlwind (Raging Waters Sydney)' ) );

		const purged = wiki.log.filter( ( l ) => l.post && l.post.action === 'purge' ).map( ( l ) => l.post.titles.split( '|' ) ).flat();
		assert.ok( purged.indexOf( 'Australia' ) !== -1 && purged.indexOf( 'Sydney Action Park' ) !== -1 );

		const left = s.leftover.value.map( ( l ) => l.title );
		assert.ok( left.indexOf( 'Template:Parques Reunidos' ) !== -1, left.join( ', ' ) );
		assert.ok( left.indexOf( 'Australia' ) !== -1 );
		assert.ok( !left.some( ( t ) => /^File:/.test( t ) ), 'file pages are left alone' );
		const w = s.leftover.value.find( ( l ) => l.title === 'Whirlwind (Raging Waters Sydney)' );
		assert.ok( !w || w.changes.every( ( c ) => c.before.indexOf( 'Raging Waters Sydney]]' ) === -1 ),
			'a closed slide isn’t offered the park’s new name' );
		const nav = s.leftover.value.find( ( l ) => l.title === 'Template:Parques Reunidos' );
		assert.deepStrictEqual( nav.changes.map( ( c ) => c.before + ' → ' + c.after ),
			[ '[[Raging Waters Sydney]] → [[Sydney Action Park]]' ] );
		await s.relabelPages( [ nav ] );
		assert.ok( P[ 'Template:Parques Reunidos' ].text.indexOf( '[[Mirabeach]][[Sydney Action Park]][[Tropical Islands]]' ) !== -1 );

		assert.strictEqual( s.failed.value, 0 );
		assert.strictEqual( s.primaryAction.value.label, 'Go to Sydney Action Park' );
	} );

	await test( 'when the park can’t move, nothing else runs', async () => {
		const { s, wiki } = await openOldPark( { failMove: 'Raging Waters Sydney' } );
		await nameThePark( s );
		s.onPrimary();
		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		assert.strictEqual( s.parkRow.value.state, 'failed' );
		assert.strictEqual( s.parkRow.value.error, 'Couldn’t move it: The page is move-protected.' );
		assert.ok( s.relinkPlans.value.every( ( p ) => p.row.state === 'skipped' ) );
		assert.strictEqual( wiki.log.filter( ( l ) => l.edit || ( l.post && l.post.action !== 'move' ) ).length, 0 );
		assert.strictEqual( s.primaryAction.value.label, 'Close' );
	} );

	// ── a name that was wrong ──────────────────────────────────────────

	// Breakers has the shape of Reef: its article already says The Breakers.
	async function openBreakers( opts ) {
		const b = boot( opts );
		b.s.open( { page: 'Breakers', kind: 'attraction' } );
		await until( () => !b.s.loading.value );
		return b;
	}

	await test( 'a title-only correction: fills in the article’s name, needs no date, moves without editing the article', async () => {
		const { s, wiki } = await openBreakers();
		const b = s.rows.value[ 0 ];
		assert.strictEqual( b.name, 'The Breakers' );
		b.newName = 'The Breakers';
		s.shared.date = '';
		assert.strictEqual( s.isNamed( b ), false, 'as a rename, that’s no change' );
		b.newName = '';
		s.shared.correction = true;
		// This fixture links the park through a redirect, which Reef doesn't.
		s.shared.parkLinks = false;
		await tick();
		assert.strictEqual( b.newName, 'The Breakers' );
		assert.strictEqual( s.oldLabel( b ), 'Breakers' );
		await until( () => s.rowTitle( b ) !== undefined );
		assert.strictEqual( s.titleLine( b ), 'Moves to The Breakers.' );
		assert.strictEqual( s.primaryAction.value.disabled, false );
		const before = wiki.pages.Breakers.text;

		s.onPrimary();
		assert.strictEqual( s.stage.value, 'review' );
		assert.strictEqual( s.summaryText.value, '1 correction.' );
		const plan = s.renamePlans.value[ 0 ];
		assert.strictEqual( s.fromLabel( plan ) + ' → ' + s.toLabel( plan ), 'Breakers → The Breakers' );
		assert.strictEqual( plan.result.text, before );
		assert.strictEqual( s.primaryAction.value.label, 'Correct' );

		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		const move = wiki.log.find( ( l ) => l.post && l.post.action === 'move' ).post;
		assert.strictEqual( move.reason, 'Corrected the page title from Breakers to The Breakers, with Rename' );
		assert.strictEqual( wiki.pages[ 'The Breakers' ].text, before );
		assert.strictEqual( wiki.pages.Breakers.text, '#REDIRECT [[The Breakers]]' );
		assert.ok( !wiki.log.some( ( l ) => l.edit === 'The Breakers' ), 'the article isn’t edited' );
		const park = wiki.pages[ 'Sydney Action Park' ].text;
		assert.ok( park.indexOf( '|[[The Breakers]]\n' ) !== -1, 'the park’s table follows the move' );
		assert.ok( s.purgeTitles.value.indexOf( 'The Breakers' ) !== -1 );
		assert.strictEqual( s.failed.value, 0 );
		assert.strictEqual( s.doneText.value, 'The name is corrected.' );
		assert.strictEqual( s.primaryAction.value.label, 'Go to The Breakers' );
	} );

	await test( 'unticking the box clears the name it filled in', async () => {
		const { s } = await openBreakers();
		s.shared.correction = true;
		await tick();
		assert.strictEqual( s.rows.value[ 0 ].newName, 'The Breakers' );
		s.shared.correction = false;
		await tick();
		assert.strictEqual( s.rows.value[ 0 ].newName, '' );
	} );

	await test( 'a correction to the name itself: no past name or sentence, and the summaries say so', async () => {
		const { s, wiki } = boot();
		s.open( { page: 'T5', kind: 'attraction' } );
		await until( () => !s.loading.value );
		const t5 = s.rows.value[ 0 ];
		s.shared.correction = true;
		t5.newName = 'T6';
		s.shared.date = 'not a date';
		await until( () => s.rowTitle( t5 ) !== undefined );
		assert.strictEqual( s.primaryAction.value.disabled, false, 'the date field isn’t in play' );
		s.onPrimary();
		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		const text = wiki.pages.T6.text;
		assert.ok( !/name\d|formerly|renamed/.test( text ), text );
		assert.ok( /\|name\s*= T6\n/.test( text ) );
		assert.strictEqual( wiki.log.find( ( l ) => l.edit === 'T6' ).params.summary, 'Corrected the name from T5 to T6, with Rename' );
	} );

	await test( 'a correction with nothing to change says so', async () => {
		const { s } = boot();
		s.open( { page: 'Aqua Tube (Raging Waters Sydney)', kind: 'attraction' } );
		await until( () => !s.loading.value );
		const a = s.rows.value[ 0 ];
		s.shared.correction = true;
		s.editTitle( a );
		a.newName = 'Aqua Tube';
		a.newTitle = 'Aqua Tube (Raging Waters Sydney)';
		await tick( 400 );
		assert.strictEqual( s.rowProblem( a ), 'That’s already its name and title.' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
	} );

	await test( 'correcting a park: closed attractions follow too, since it was never called that', async () => {
		const { s, wiki } = await openOldPark();
		s.shared.correction = true;
		s.parkRow.value.newName = 'Sydney Action Park';
		await until( () => s.rowTitle( s.parkRow.value ) !== undefined, 3000 );
		await tick( 400 );
		assert.ok( s.requalified.value.some( ( r ) => r.title === 'Whirlwind (Raging Waters Sydney)' ) );
		s.onPrimary();
		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		const P = wiki.pages;
		assert.ok( P[ 'Whirlwind (Sydney Action Park)' ].text.indexOf( '|park         = [[Sydney Action Park]]' ) !== -1 );
		const park = P[ 'Sydney Action Park' ].text;
		assert.ok( park.indexOf( "'''Sydney Action Park''' is a water park" ) !== -1, park.slice( 0, 800 ) );
		assert.ok( park.indexOf( '|name2        = Sydney Action Park\n' ) !== -1, 'the current slot takes the name' );
		assert.ok( park.indexOf( '|name1        = Wet\'n\'Wild Sydney\n' ) !== -1, 'an earlier name stays' );
		assert.ok( !/name3/.test( park ) );
		assert.ok( park.indexOf( 'Raging Waters Sydney was renamed' ) === -1 );
		assert.strictEqual( wiki.log.find( ( l ) => l.post && l.post.action === 'move' ).post.reason,
			'Corrected the name from Raging Waters Sydney to Sydney Action Park, with Rename' );
		assert.strictEqual( s.failed.value, 0 );
	} );

	await test( 'a purge past the wiki’s limit is tried again for the pages it skipped', async () => {
		const real = setTimeout;
		global.setTimeout = ( fn, ms, ...a ) => real( fn, ms >= 30000 ? 5 : ms, ...a );
		try {
			const { s, wiki } = await openOldPark( { linkLimit: 7 } );
			await nameThePark( s );
			s.onPrimary();
			const want = s.purgeTitles.value.slice();
			s.onPrimary();
			await until( () => s.stage.value === 'done', 12000 );
			assert.strictEqual( s.steps.purge, 'done' );
			const asks = wiki.log.filter( ( l ) => l.post && l.post.action === 'purge' ).map( ( l ) => l.post.titles.split( '|' ) );
			assert.ok( asks.length > Math.ceil( want.length / 10 ), 'some pages were asked for twice' );
			const last = {};
			asks.flat().forEach( ( t ) => { last[ t ] = ( last[ t ] || 0 ) + 1; } );
			assert.deepStrictEqual( Object.keys( last ).sort(), want.slice().sort(), 'every page, and only those' );
		} finally {
			global.setTimeout = real;
		}
	} );

	await test( 'a manufacturer lists its products, and starts from its own name to correct', async () => {
		const { s } = await openMaker();
		assert.strictEqual( s.fatal.value, '' );
		assert.strictEqual( s.shared.correction, true, 'products and manufacturers are only corrected' );
		assert.deepStrictEqual( s.rows.value.map( ( r ) => r.name ), [ 'Condor', 'Musik Express', 'Round-Up', 'Twister' ] );
		assert.strictEqual( s.parkRow.value.newName, 'Heinz Fahtz' );
		assert.strictEqual( s.primaryAction.value.disabled, true, 'nothing changed yet' );
		assert.ok( s.purgeTitles.value.indexOf( 'Silver Bullet (Six Flags Darien Lake)' ) !== -1, 'its rides are refreshed' );
	} );

	await test( 'correcting a manufacturer: its products, their categories and its own follow', async () => {
		const { s, wiki } = await openMaker();
		s.parkRow.value.newName = 'Heinz Fähtz';
		await until( () => s.rowTitle( s.parkRow.value ) === 'Heinz Fähtz', 3000 );
		await tick( 500 );
		assert.strictEqual( s.requalified.value.length, 4 );
		s.onPrimary();
		assert.strictEqual( s.stage.value, 'review' );
		await tick( 400 );
		const moves = s.catMoves.value.map( ( c ) => c.from + ' → ' + c.to ).sort();
		assert.deepStrictEqual( moves, [
			'Category:Condor (Heinz Fahtz product) → Category:Condor (Heinz Fähtz product)',
			'Category:Heinz Fahtz rides by product → Category:Heinz Fähtz rides by product',
			'Category:Heinz Fahtz → Category:Heinz Fähtz',
			'Category:Musik Express (Heinz Fahtz product) → Category:Musik Express (Heinz Fähtz product)',
			'Category:Rides manufactured by Heinz Fahtz → Category:Rides manufactured by Heinz Fähtz',
			'Category:Round-Up (Heinz Fahtz product) → Category:Round-Up (Heinz Fähtz product)',
			'Category:Twister (Heinz Fahtz product) → Category:Twister (Heinz Fähtz product)'
		], 'only the ones that exist' );
		assert.ok( s.parkPlan.value.links.some( ( c ) => c.after === '[[Matterhorn (Heinz Fähtz product)|Matterhorn]]' ) );
		s.onPrimary();
		await until( () => s.stage.value === 'done', 15000 );
		assert.strictEqual( s.failed.value, 0 );
		const P = wiki.pages;
		const maker = P[ 'Heinz Fähtz' ].text;
		assert.ok( maker.indexOf( '|name         = Heinz Fähtz\n' ) !== -1 && maker.indexOf( "'''Heinz Fähtz''' was" ) !== -1 );
		assert.ok( maker.indexOf( '[[Autoscooter (Heinz Fähtz product)|Autoscooter]]' ) !== -1 );
		const tw = P[ 'Twister (Heinz Fähtz product)' ].text;
		assert.ok( tw.indexOf( '|manufacturer = [[Heinz Fähtz]]' ) !== -1 );
		assert.ok( tw.indexOf( '[[Category:Products manufactured by Heinz Fähtz]]' ) !== -1, 'a category nobody created is retagged too' );
		assert.strictEqual( P[ 'Category:Twister (Heinz Fähtz product)' ].text, '[[Category:Heinz Fähtz rides by product]]' );
		assert.ok( /^#REDIRECT \[\[:Category:Heinz Fähtz\]\]/.test( P[ 'Category:Heinz Fahtz' ].text ) );
		const purged = wiki.log.filter( ( l ) => l.post && l.post.action === 'purge' ).flatMap( ( l ) => l.post.titles.split( '|' ) );
		[ 'Heinz Fähtz', 'Twister (Heinz Fähtz product)', 'Blue Hawaii', 'Tai-Fun' ].forEach( ( t ) => assert.ok( purged.indexOf( t ) !== -1, t ) );
		const firstPurge = wiki.log.findIndex( ( l ) => l.post && l.post.action === 'purge' );
		const lastCatMove = wiki.log.map( ( l ) => l.post && l.post.action === 'move' && /^Category:/.test( l.post.from ) ).lastIndexOf( true );
		assert.ok( lastCatMove < firstPurge, 'categories exist before their pages are refreshed' );
		const blue = s.leftover.value.find( ( l ) => l.title === 'Blue Hawaii' );
		assert.ok( blue, s.leftover.value.map( ( l ) => l.title ).join( ', ' ) );
		const afters = blue.changes.map( ( c ) => c.after );
		[ '[[Heinz Fähtz]]', '[[Twister (Heinz Fähtz product)|Twister]]', '[[Category:Rides manufactured by Heinz Fähtz]]',
			'[[Category:Twister (Heinz Fähtz product)]]' ].forEach( ( t ) => assert.ok( afters.indexOf( t ) !== -1, t + ' in ' + afters.join( ' ' ) ) );
		await s.relabelPages( s.leftover.value );
		const b = P[ 'Blue Hawaii' ].text;
		assert.strictEqual( b.indexOf( 'Fahtz' ), -1, b );
		assert.ok( wiki.log.some( ( l ) => l.edit === 'Blue Hawaii' && l.params.summary === 'Links and categories use the corrected names, with Rename' ) );
		assert.strictEqual( wiki.log.find( ( l ) => l.post && l.post.action === 'move' && l.post.from === 'Category:Heinz Fahtz' ).post.reason,
			'Corrected the name from Heinz Fahtz to Heinz Fähtz, with Rename' );
	} );

	await test( 'correcting a product: its qualifier stays, its category moves and names the new title', async () => {
		const { s, wiki } = await openProduct( 'Nautlius (WhiteWater West product)' );
		const row = s.rows.value[ 0 ];
		assert.strictEqual( row.newName, 'Nautlius' );
		assert.strictEqual( s.park.value.page, 'WhiteWater West' );
		row.newName = 'Nautilus';
		await until( () => s.rowTitle( row ) === 'Nautilus (WhiteWater West product)', 3000 );
		await tick( 400 );
		s.onPrimary();
		await tick( 200 );
		assert.deepStrictEqual( s.catMoves.value.map( ( c ) => c.to ), [ 'Category:Nautilus (WhiteWater West product)' ] );
		s.onPrimary();
		await until( () => s.stage.value === 'done', 12000 );
		assert.strictEqual( s.failed.value, 0 );
		const P = wiki.pages;
		assert.ok( P[ 'Nautilus (WhiteWater West product)' ].text.indexOf( "'''Nautilus''' is a [[tube]]" ) !== -1 );
		assert.strictEqual( P[ 'Category:Nautilus (WhiteWater West product)' ].text,
			'{{product category|type=water slide|manufacturer=WhiteWater West|article=Nautilus (WhiteWater West product)}}' );
		assert.ok( wiki.log.some( ( l ) => l.post && l.post.action === 'purge' && l.post.titles.split( '|' ).indexOf( 'Spin Out' ) !== -1 ),
			'its installations are refreshed' );
		const spin = s.leftover.value.find( ( l ) => l.title === 'Spin Out' );
		assert.deepStrictEqual( spin.changes.map( ( c ) => c.after ), [
			'[[Nautilus (WhiteWater West product)|Nautilus]]', '[[Category:Nautilus (WhiteWater West product)]]' ] );
	} );

	await test( 'a product whose name is right can still have its title corrected', async () => {
		const { s } = await openProduct( 'Kite Flyer' );
		const row = s.rows.value[ 0 ];
		assert.strictEqual( row.newName, 'Kite Flyer' );
		assert.strictEqual( s.isNamed( row ), false );
		assert.strictEqual( s.showsTitle( row ), true, 'the title line is there to change' );
		s.editTitle( row );
		row.newTitle = 'Kite Flyer (Zamperla product)';
		await tick( 500 );
		assert.strictEqual( s.isNamed( row ), true );
		assert.strictEqual( s.rowProblem( row ), '' );
		assert.strictEqual( s.primaryAction.value.disabled, false );
	} );

	await test( 'a list field’s name in a title is broken up before Cargo sees it', async () => {
		const f = nautliusFixtures();
		f[ 'Multi Mover (ETF Product)' ] = '{{Infobox ride product\n|name = Multi Mover\n|manufacturer = [[ETF]]\n}}\n\'\'\'Multi Mover\'\'\' is a ride.\n';
		const b = boot( { fixtures: f } );
		b.s.open( { page: 'Multi Mover (ETF Product)', kind: 'product' } );
		await until( () => !b.s.loading.value );
		await tick( 100 );
		const where = b.wiki.log.filter( ( l ) => l.get && l.get.action === 'cargoquery' && /Product HOLDS/.test( l.get.where ) )[ 0 ].get.where;
		assert.ok( where.indexOf( '(ETF Pr\\oduct)' ) !== -1, where );
		assert.ok( where.indexOf( '(ETF Product)' ) === -1 );
	} );

	console.log( `\n${ passed } passed` );
} )();
