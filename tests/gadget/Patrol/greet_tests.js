/*
 * Thank and welcome through the real patrol-api.js, against a fake mw.Api that
 * records what would be sent.
 *
 * Run:  node Gadgets/Patrol-harness/greet_tests.js
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );

let talk = null, registration = '', sent = [], fail = null, tagDefined = true;

function answer( p ) {
	if ( p.list === 'tags' ) {
		return { query: { tags: tagDefined ? [ { name: 'patroltool', defined: true } ] : [] } };
	}
	if ( p.list === 'users' ) {
		return { query: { users: [ { name: p.ususers, editcount: 1, registration: registration } ], pages: [ { missing: talk === null } ] } };
	}
	if ( p.prop === 'revisions|info' ) {
		return { query: { pages: [ talk === null ? { title: p.titles, missing: true } :
			{ title: p.titles, revisions: [ { timestamp: 'x', slots: { main: { content: talk } } } ] } ] } };
	}
	throw new Error( 'unexpected read ' + JSON.stringify( p ) );
}
function write( token, p ) {
	if ( fail ) {
		return { then: ( ok, no ) => no( fail, { error: { info: 'Rate limited.' } } ) };
	}
	sent.push( Object.assign( { TOKEN: token }, p ) );
	return Promise.resolve( { result: { success: 1 } } );
}
global.mw = {
	config: { get: () => 'ExampleAdmin' },
	Api: function () {
		this.get = ( p ) => Promise.resolve( answer( p ) );
		this.postWithToken = write;
		this.postWithEditToken = ( p ) => write( 'edit', p );
	}
};
const api = require( path.join( __dirname, '..', 'Patrol', 'patrol-api.js' ) );

let pass = 0, failed = 0;
async function t( name, fn ) {
	sent = []; fail = null;
	try {
		await fn(); pass++;
	} catch ( e ) {
		failed++; console.log( 'FAIL ' + name + '\n  ' + e.message );
	}
}

( async function () {
	registration = new Date( Date.now() - 86400000 ).toISOString();

	await t( 'thank sends the revision, untagged, and is remembered', async () => {
		assert.ok( !api.isThanked( 55 ) );
		await api.thank( 55 );
		assert.deepStrictEqual( sent, [ { TOKEN: 'csrf', action: 'thank', rev: 55 } ] );
		assert.ok( api.isThanked( 55 ) );
	} );
	await t( 'a refused thank gives the wiki\'s words and can be tried again', async () => {
		fail = 'ratelimited';
		await assert.rejects( api.thank( 56 ), /Rate limited\./ );
		assert.ok( !api.isThanked( 56 ) );
	} );
	await t( 'welcome is substituted, signed and under the usual heading', async () => {
		talk = null;
		assert.strictEqual( ( await api.editorInfo( 'New' ) ).needsWelcome, true );
		assert.strictEqual( await api.postWelcome( 'New' ), true );
		assert.strictEqual( sent.length, 1 );
		assert.deepStrictEqual( sent[ 0 ], {
			TOKEN: 'edit', action: 'edit', title: 'User talk:New', section: 'new',
			sectiontitle: 'Welcome to Coasterpedia',
			text: '{{subst:User welcome message}} ' + '~'.repeat( 4 ), tags: 'patroltool'
		} );
		assert.strictEqual( ( await api.editorInfo( 'New' ) ).needsWelcome, false, 'not offered again this session' );
	} );
	await t( 'someone else welcomed them since: nothing is posted', async () => {
		talk = '== Welcome to Coasterpedia ==\nHello and welcome';
		assert.strictEqual( await api.postWelcome( 'Other' ), false );
		assert.strictEqual( sent.length, 0 );
	} );
	await t( 'a refused welcome is still offered', async () => {
		talk = null; fail = 'x';
		await assert.rejects( api.postWelcome( 'Third' ), /Rate limited\./ );
		assert.strictEqual( ( await api.editorInfo( 'Third' ) ).needsWelcome, true );
	} );

	console.log( `\n${ pass } passed, ${ failed } failed` );
	process.exit( failed ? 1 : 0 );
}() );
