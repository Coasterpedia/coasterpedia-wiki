/*
 * Offline checks for disambiguate-dialog.vue's setup(), run end to end
 * against fake-wiki.js (Multifom before it was disambiguated by hand).
 *
 * Run:  node Gadgets/Disambiguate-harness/dialog_tests.js
 *
 * Needs the Vue SFC parser, which lives in the ImageWizard harness's
 * node_modules (npm install there once — see its README). Each full run
 * waits out the dialog's 3s settle before its final check.
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );
const fs = require( 'fs' );

const REPO = path.resolve( __dirname, '..' );
const HARNESS = path.join( REPO, 'ImageWizard-harness', 'node_modules' );
const { parse } = require( path.join( HARNESS, '@vue/compiler-sfc' ) );
const vue = require( path.join( HARNESS, 'vue' ) );
const wt = require( '../Disambiguate/disambiguate-wikitext.js' );
const makeFakeWiki = require( './fake-wiki.js' );

let reloaded = 0;
global.window = { location: { reload() { reloaded++; } } };

const script = parse( fs.readFileSync( path.join( REPO, 'Disambiguate', 'disambiguate-dialog.vue' ), 'utf8' ) ).descriptor.script.content;

function boot( opts ) {
	const wiki = makeFakeWiki( wt, opts );
	global.mw = wiki.mw;
	const mod = { exports: {} };
	new Function( 'require', 'module', 'exports', script )(
		( n ) => n === 'vue' ? vue : n === '@wikimedia/codex' ? {} : wt, mod, mod.exports );
	const s = mod.exports.setup();
	return { wiki, s };
}

const tick = ( ms = 30 ) => new Promise( ( r ) => setTimeout( r, ms ) );
async function until( fn, ms = 8000 ) {
	const end = Date.now() + ms;
	while ( !fn() ) {
		if ( Date.now() > end ) { throw new Error( 'timed out' ); }
		await tick();
	}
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
	await test( 'reads the page: suggested title, and each linking page sorted into edit / redirect / purge', async () => {
		const { s } = boot();
		s.open( { page: 'Multifom', kind: 'attraction' } );
		await until( () => !s.loading.value );
		assert.strictEqual( s.fatal.value, '' );
		assert.strictEqual( s.newTitle.value, 'Multifom (Zolotaya Bukhta)' );
		assert.deepStrictEqual( s.edits.value.map( ( i ) => i.title ), [
			'Windigo (Zolotaya Bukhta)', 'Zolotaya Bukhta', 'User talk:ExampleAdmin',
			'File:Kamikaze & Freefall & Multifom & Kosichka (Zolotaya Bukhta) 2013 01.jpg',
			'File:Multifom (Zolotaya Bukhta) 01.jpg', 'File:Multifom (Zolotaya Bukhta) 2005 01.jpg',
			'File:Multifom (Zolotaya Bukhta) 2013 01.jpg'
		] );
		assert.deepStrictEqual( s.redirects.value.map( ( i ) => i.title ), [ 'Multi-fom' ] );
		assert.deepStrictEqual( s.purges.value.map( ( i ) => i.title ).sort(), [
			'Black Hole (Zolotaya Bukhta)', 'Boomerang (Zolotaya Bukhta)', 'Freefall (Zolotaya Bukhta; opened 2004)',
			'Kosichka', 'Tabagan'
		] );
		// The user talk page is shown but left as written.
		assert.strictEqual( s.editCount.value, 6 );
		assert.deepStrictEqual( s.keptAsWritten.value, [ 'User talk:ExampleAdmin' ] );
		const park = s.edits.value.find( ( i ) => i.title === 'Zolotaya Bukhta' );
		assert.deepStrictEqual( s.uniqueChanges( park ), [ { before: '[[Multifom]]', after: '[[Multifom (Zolotaya Bukhta)|Multifom]]' } ] );
		assert.strictEqual( s.primaryAction.value.disabled, false );
	} );

	await test( 'a taken title is refused before anything runs', async () => {
		const { s } = boot();
		s.open( { page: 'Multifom', kind: 'attraction' } );
		await until( () => !s.loading.value );
		s.newTitle.value = 'Zolotaya Bukhta (Gelendzhik)';
		await tick( 450 );
		assert.strictEqual( s.titleProblem.value, 'A page with this title already exists.' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
		s.newTitle.value = 'Multifom';
		assert.strictEqual( s.titleProblem.value, 'That’s the title it has now.' );
		s.newTitle.value = 'Talk:Multifom';
		assert.strictEqual( s.titleProblem.value, 'Keep it an article, with no namespace prefix.' );
	} );

	await test( 'the full run: move, disambiguation page, links, redirect, purge, then nothing links to it', async () => {
		const { s, wiki } = boot();
		s.open( { page: 'Multifom', kind: 'attraction' } );
		await until( () => !s.loading.value );
		s.onPrimary();
		await until( () => s.phase.value === 'done', 10000 );

		const P = wiki.pages;
		assert.ok( P[ 'Multifom (Zolotaya Bukhta)' ].text.indexOf( '|name         = Multifom' ) !== -1, 'moved' );
		assert.strictEqual( P.Multifom.text, '{{Disambiguation page}}' );
		assert.ok( P[ 'Zolotaya Bukhta' ].text.indexOf( '|[[Multifom (Zolotaya Bukhta)|Multifom]]\n' ) !== -1 );
		assert.ok( P[ 'File:Multifom (Zolotaya Bukhta) 01.jpg' ].text.indexOf( '|attraction=Multifom (Zolotaya Bukhta)\n' ) !== -1 );
		assert.strictEqual( P[ 'Multi-fom' ].text, '#REDIRECT [[Multifom (Zolotaya Bukhta)]]' );
		assert.strictEqual( P[ 'User talk:ExampleAdmin' ].text, 'Made [[Multifom]] tonight. Alex', 'talk page left alone' );

		const move = wiki.log.find( ( l ) => l.post && l.post.action === 'move' ).post;
		assert.strictEqual( move.noredirect, 1 );
		assert.strictEqual( move.movetalk, undefined, 'no talk page to move' );
		const disamb = wiki.log.find( ( l ) => l.post && l.post.action === 'edit' ).post;
		assert.strictEqual( disamb.createonly, 1 );
		const purged = wiki.log.filter( ( l ) => l.post && l.post.action === 'purge' )
			.map( ( l ) => l.post.titles.split( '|' ) ).flat();
		assert.ok( purged.indexOf( 'Tabagan' ) !== -1 && purged.indexOf( 'Multifom (Zolotaya Bukhta)' ) !== -1 );
		assert.ok( wiki.log.filter( ( l ) => l.post && l.post.action === 'purge' ).every( ( l ) => l.post.forcelinkupdate === 1 ) );
		wiki.log.filter( ( l ) => l.edit ).forEach( ( l ) => {
			assert.strictEqual( l.params.minor, true );
			assert.strictEqual( l.params.watchlist, 'nochange' );
		} );

		// Only the talk page, by choice, still links; it isn't reported as a leftover.
		assert.deepStrictEqual( wiki.backlinks( 'Multifom' ).map( ( l ) => l.title ), [ 'User talk:ExampleAdmin' ] );
		assert.deepStrictEqual( s.leftover.value, [] );
		assert.strictEqual( s.failed.value, 0 );
		assert.strictEqual( s.steps.check, 'done' );
		assert.strictEqual( s.primaryAction.value.label, 'Go to Multifom (Zolotaya Bukhta)' );
		assert.strictEqual( s.defaultAction.value.label, 'View the disambiguation page' );
	} );

	await test( 'an account that can’t suppress the redirect overwrites it instead', async () => {
		const { s, wiki } = boot( { suppress: false } );
		s.open( { page: 'Multifom', kind: 'attraction' } );
		await until( () => !s.loading.value );
		s.onPrimary();
		await until( () => s.phase.value === 'done', 10000 );
		const move = wiki.log.find( ( l ) => l.post && l.post.action === 'move' ).post;
		assert.strictEqual( move.noredirect, undefined );
		const disamb = wiki.log.find( ( l ) => l.post && l.post.action === 'edit' ).post;
		assert.strictEqual( disamb.createonly, undefined );
		assert.strictEqual( wiki.pages.Multifom.text, '{{Disambiguation page}}' );
	} );

	await test( 'a failed move changes nothing and returns to the form', async () => {
		const { s, wiki } = boot( { failMove: 'protectedpage' } );
		s.open( { page: 'Multifom', kind: 'attraction' } );
		await until( () => !s.loading.value );
		s.onPrimary();
		await until( () => s.phase.value === 'review' && s.moveError.value );
		assert.strictEqual( s.moveError.value, 'Couldn’t move the page: The page is move-protected.' );
		assert.ok( wiki.pages.Multifom.text.indexOf( '{{Infobox water slide' ) === 0 );
		assert.ok( !wiki.log.some( ( l ) => l.edit || ( l.post && l.post.action === 'edit' ) ), 'no edits' );
	} );

	console.log( `\n${ passed } passed` );
} )();
