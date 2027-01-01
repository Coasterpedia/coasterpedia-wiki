/*
 * Offline checks for resort-box-dialog.vue's setup(), run end to end against
 * fake-wiki.js.
 *
 * Run:  node Gadgets/ResortBox-harness/dialog_tests.js
 *
 * Needs the Vue SFC parser, which lives in the ImageWizard harness's
 * node_modules (npm install there once — see its README).
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );
const fs = require( 'fs' );
const Module = require( 'module' );

const REPO = path.resolve( __dirname, '..' );
const HARNESS = path.join( REPO, 'ImageWizard-harness', 'node_modules' );
const { parse } = require( path.join( HARNESS, '@vue/compiler-sfc' ) );
const vue = require( path.join( HARNESS, 'vue' ) );

const origResolve = Module._resolveFilename;
Module._resolveFilename = function ( req, parent, ...rest ) {
	if ( req === './relocate-wikitext.js' ) { return path.join( REPO, 'Relocate', 'relocate-wikitext.js' ); }
	return origResolve.call( this, req, parent, ...rest );
};
const wt = require( '../ResortBox/resort-box-wikitext.js' );
const makeFakeWiki = require( './fake-wiki.js' );

let reloaded = 0;
global.window = { location: { reload() { reloaded++; } } };
global.$ = makeFakeWiki.jQueryShim;
global.DOMParser = function () {};
global.DOMParser.prototype.parseFromString = function ( html ) {
	const m = /<div class="imagesubjects-data">([\s\S]*)<\/div>/.exec( html );
	return { querySelector: () => m ? { textContent: m[ 1 ] } : null };
};

const script = parse( fs.readFileSync( path.join( REPO, 'ResortBox', 'resort-box-dialog.vue' ), 'utf8' ) ).descriptor.script.content;

function boot( opts ) {
	const wiki = makeFakeWiki( wt, opts );
	global.mw = wiki.mw;
	const mod = { exports: {} };
	new Function( 'require', 'module', 'exports', script )(
		( n ) => n === 'vue' ? vue : n === '@wikimedia/codex' ? {} : wt, mod, mod.exports );
	const s = mod.exports.setup();
	return { wiki, s };
}

const tick = ( ms = 20 ) => new Promise( ( r ) => setTimeout( r, ms ) );
async function until( fn, ms = 5000 ) {
	const end = Date.now() + ms;
	while ( !fn() ) {
		if ( Date.now() > end ) { throw new Error( 'timed out' ); }
		await tick();
	}
}
const kinds = ( s ) => s.rows.value.map( ( r ) => r.target + ':' + s.planOf( r ).kind );
const edits = ( wiki ) => wiki.log.filter( ( l ) => l.edit ).map( ( l ) => l.edit );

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
	await test( 'a park in a resort opens on that resort, with nothing to change', async () => {
		const { s } = boot();
		s.open( { page: 'Alton Towers' } );
		await until( () => !s.loading.value && s.rows.value.length && !s.ready.value && s.rows.value.every( ( r ) => s.planOf( r ).kind !== 'loading' ) );
		assert.strictEqual( s.mode.value, 'existing' );
		assert.strictEqual( s.chosen.value, 'Template:Alton Towers Resort' );
		assert.strictEqual( s.currentResort.value, 'Template:Alton Towers Resort' );
		assert.strictEqual( s.name.value, 'Alton Towers Resort' );
		assert.deepStrictEqual( kinds( s ), [ 'Alton Towers:has', 'Alton Towers Waterpark:has' ] );
		assert.strictEqual( s.primaryAction.value.label, 'Nothing to change' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
		assert.strictEqual( s.resortItems.value.length, 3 );
	} );

	await test( 'a park a box lists but whose page lacks it: offered the box, template left alone', async () => {
		const { s, wiki } = boot();
		s.open( { page: 'Yomiuriland' } );
		await until( () => s.ready.value );
		assert.strictEqual( s.chosen.value, 'Template:Yomiuriland' );
		assert.strictEqual( s.currentResort.value, '' );
		assert.deepStrictEqual( kinds( s ), [ 'Yomiuriland:add' ] );
		s.onPrimary();
		await until( () => s.phase.value === 'done' );
		assert.deepStrictEqual( edits( wiki ), [ 'Yomiuriland' ] );
		assert.ok( wiki.pages.Yomiuriland.text.indexOf( '}}\n{{Yomiuriland}}\n\n\'\'\'Yomiuriland' ) !== -1 );
		assert.strictEqual( s.wrapperState.value, '' );
		assert.strictEqual( s.doneText.value, 'Added the box to 1 park.' );
	} );

	await test( 'new resort: template follows the name, redirect resolved, box on both pages', async () => {
		const { s, wiki } = boot();
		s.open( { page: 'Brean Theme Park' } );
		await until( () => !s.loading.value );
		assert.strictEqual( s.mode.value, 'new' );
		assert.deepStrictEqual( s.rows.value.map( ( r ) => r.target ), [ 'Brean Theme Park' ] );
		s.name.value = 'Brean Leisure Park';
		await tick();
		assert.strictEqual( s.templateTitle.value, 'Template:Brean Leisure Park' );
		s.onAddInput( 'Brean' );
		await until( () => s.addItems.value.length );
		assert.deepStrictEqual( s.addItems.value.map( ( i ) => i.value ), [ 'Brean Splash Waterpark' ] );
		// Typed by hand as the redirect, as an editor might.
		s.onAddSelect( 'Brean Splash' );
		await until( () => s.ready.value );
		assert.deepStrictEqual( kinds( s ), [ 'Brean Theme Park:add', 'Brean Splash:add' ] );
		s.onPrimary();
		await until( () => s.phase.value === 'done' );
		assert.strictEqual( wiki.pages[ 'Template:Brean Leisure Park' ].text,
			'{{Resort side box|resort_name=Brean Leisure Park\n|parks_list=\n* [[Brean Theme Park]]\n* [[Brean Splash]]\n}}' +
			'<noinclude>[[Category:Resort side notice templates]]</noinclude>' );
		assert.deepStrictEqual( edits( wiki ), [ 'Brean Theme Park', 'Brean Splash Waterpark' ] );
		assert.ok( wiki.pages[ 'Brean Splash Waterpark' ].text.indexOf( '}}\n{{Brean Leisure Park}}\n' ) !== -1 );
		assert.strictEqual( wiki.pages[ 'Brean Splash' ].text, '#REDIRECT [[Brean Splash Waterpark]]' );
		const create = wiki.log.find( ( l ) => l.post && l.post.title === 'Template:Brean Leisure Park' ).post;
		assert.strictEqual( create.createonly, 1 );
		assert.strictEqual( create.summary, 'New resort box for Brean Leisure Park: Brean Theme Park, Brean Splash, with ResortBox' );
		assert.strictEqual( s.doneText.value, 'Created Template:Brean Leisure Park. Added the box to 2 parks.' );
		s.onPrimary();
		assert.strictEqual( reloaded, 1 );
	} );

	await test( 'new resort with an existing wrapper\'s title is refused and pointed at it', async () => {
		const { s } = boot();
		s.open( { page: 'Brean Theme Park' } );
		await until( () => !s.loading.value );
		s.name.value = 'Alton Towers Resort';
		await tick( 400 );
		assert.match( s.titleProblem.value, /has a box already/ );
		assert.strictEqual( s.ready.value, false );
		s.titleTouched.value = true;
		s.templateTitle.value = 'Template:Park footer';
		await tick( 450 );
		assert.strictEqual( s.titleProblem.value, 'A template with this title exists already.' );
		s.templateTitle.value = 'Alton Towers Resort';
		await tick();
		assert.match( s.titleProblem.value, /start it with “Template:”/ );
	} );

	await test( 'a park in another resort is left alone; a page with no infobox is refused', async () => {
		const { s, wiki } = boot();
		s.open( { page: 'Brean Theme Park' } );
		await until( () => !s.loading.value );
		s.name.value = 'Mixed';
		s.onAddSelect( 'Rulantica' );
		s.onAddSelect( 'Alton Towers Hotel' );
		s.onAddSelect( 'Nowhere Park' );
		await until( () => s.ready.value );
		assert.deepStrictEqual( kinds( s ), [ 'Brean Theme Park:add', 'Rulantica:other', 'Alton Towers Hotel:noinfobox', 'Nowhere Park:missing' ] );
		assert.strictEqual( s.planText( s.planOf( s.rows.value[ 1 ] ) ), 'Its page shows the Europa-Park Erlebnis-Resort box. Left as it is.' );
		s.onPrimary();
		await until( () => s.phase.value === 'done' );
		assert.deepStrictEqual( edits( wiki ), [ 'Brean Theme Park' ] );
		assert.ok( wiki.pages[ 'Template:Mixed' ].text.indexOf( '* [[Nowhere Park]]' ) !== -1 );
	} );

	await test( 'editing a resort: relabel, add, take one out, and the purge reaches the page left showing it', async () => {
		const { s, wiki } = boot();
		s.open( { page: 'Alton Towers' } );
		await until( () => !s.loading.value && s.rows.value.length === 2 && s.rows.value.every( ( r ) => s.planOf( r ).kind !== 'loading' ) );
		s.rows.value[ 0 ].display = 'The park';
		s.rows.value[ 0 ].edited = true;
		s.onAddSelect( 'Brean Theme Park' );
		s.removeRow( 1 );
		await until( () => s.ready.value );
		assert.deepStrictEqual( s.removed.value.map( ( r ) => r.target + ':' + r.plan.kind ), [ 'Alton Towers Waterpark:has' ] );
		assert.strictEqual( s.primaryAction.value.label, 'Save' );
		s.onPrimary();
		await until( () => s.phase.value === 'done' );
		assert.strictEqual( wiki.pages[ 'Template:Alton Towers Resort' ].text,
			'{{Resort side box|resort_name=Alton Towers Resort\n|parks_list=\n* [[Alton Towers|The park]]\n* [[Brean Theme Park]]\n}}' +
			'<noinclude>[[Category:Resort side notice templates]]</noinclude>' );
		assert.deepStrictEqual( edits( wiki ), [ 'Template:Alton Towers Resort', 'Brean Theme Park', 'Alton Towers Waterpark' ] );
		assert.strictEqual( wiki.pages[ 'Alton Towers Waterpark' ].text.indexOf( '{{Alton Towers Resort}}' ), -1 );
		assert.ok( wiki.pages[ 'Alton Towers Waterpark' ].text.startsWith( '{{Infobox amusement park' ) );
		const purge = wiki.log.filter( ( l ) => l.post && l.post.action === 'purge' ).map( ( l ) => l.post.titles );
		assert.deepStrictEqual( purge, [ 'Alton Towers' ] );
		assert.strictEqual( s.doneText.value, 'Saved Template:Alton Towers Resort. Added the box to 1 park. Took it off 1 park.' );
	} );

	await test( 'a taken-out park put back is its old line again, and nothing is taken off', async () => {
		const { s } = boot();
		s.open( { page: 'Alton Towers' } );
		await until( () => !s.loading.value && s.rows.value.length === 2 && s.rows.value.every( ( r ) => s.planOf( r ).kind !== 'loading' ) );
		s.removeRow( 1 );
		s.onAddSelect( 'Alton Towers Waterpark' );
		await tick();
		assert.deepStrictEqual( s.removed.value, [] );
		assert.strictEqual( s.primaryAction.value.label, 'Nothing to change' );
	} );

	await test( 'a failed page edit is marked and counted; the rest carry on', async () => {
		const { s, wiki } = boot( { failEdit: [ 'Brean Theme Park' ] } );
		s.open( { page: 'Brean Theme Park' } );
		await until( () => !s.loading.value );
		s.name.value = 'Brean Leisure Park';
		s.onAddSelect( 'Brean Splash Waterpark' );
		await until( () => s.ready.value );
		s.onPrimary();
		await until( () => s.phase.value === 'done' );
		assert.strictEqual( s.rows.value[ 0 ].state, 'failed' );
		assert.match( s.rows.value[ 0 ].error, /protected/ );
		assert.strictEqual( s.rows.value[ 1 ].state, 'done' );
		assert.strictEqual( s.failed.value, 1 );
		assert.ok( wiki.pages[ 'Brean Splash Waterpark' ].text.indexOf( '{{Brean Leisure Park}}' ) !== -1 );
	} );

	await test( 'switching to New and back keeps what was typed for the new resort', async () => {
		const { s } = boot();
		s.open( { page: 'Brean Theme Park' } );
		await until( () => !s.loading.value );
		s.name.value = 'Draft name';
		await tick();
		s.setMode( 'existing' );
		s.chosen.value = 'Template:Yomiuriland';
		await tick();
		assert.strictEqual( s.name.value, 'Yomiuriland' );
		assert.deepStrictEqual( s.rows.value.map( ( r ) => r.target ), [ 'Yomiuriland', 'Brean Theme Park' ] );
		s.setMode( 'new' );
		await tick();
		assert.strictEqual( s.name.value, 'Draft name' );
		assert.strictEqual( s.templateTitle.value, 'Template:Draft name' );
		assert.deepStrictEqual( s.rows.value.map( ( r ) => r.target ), [ 'Brean Theme Park' ] );
	} );

	console.log( '\n' + passed + ' passed' );
} )();
