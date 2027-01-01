/*
 * Offline checks for the note strip in needs-work.js: the real gadget code on a
 * small fake DOM and a fake API, clicked through each state. Checks what gets
 * written to the talk page, not how it looks.
 *
 * Run:  node Gadgets/NeedsWork-harness/strip_tests.js
 */
'use strict';
const assert = require( 'assert' );
const fs = require( 'fs' );
const path = require( 'path' );

const nw = require( path.join( __dirname, '..', 'Patrol', 'needs-work-wikitext.js' ) );
const VOCAB = require( path.join( __dirname, '..', 'Patrol', 'patrol-reasons.json' ) );

// ── fake DOM ────────────────────────────────────────────────────────────────
class Node {
	constructor( tag ) {
		this.tagName = tag.toUpperCase();
		this.children = [];
		this.attrs = {};
		this.cls = new Set();
		this.listeners = {};
		this.text = '';
		this.parent = null;
		const self = this;
		this.classList = {
			add: ( c ) => self.cls.add( c ),
			remove: ( c ) => self.cls.delete( c ),
			contains: ( c ) => self.cls.has( c ),
			toggle: ( c, on ) => ( on ? self.cls.add( c ) : self.cls.delete( c ) )
		};
	}
	set className( v ) { this.cls = new Set( String( v ).split( /\s+/ ).filter( Boolean ) ); }
	get className() { return [ ...this.cls ].join( ' ' ); }
	set textContent( v ) { this.children = []; this.text = String( v ); }
	get textContent() { return this.text + this.children.map( ( c ) => c.textContent ).join( '' ); }
	appendChild( c ) {
		if ( c.tagName === '#FRAG' ) {
			c.children.forEach( ( k ) => this.appendChild( k ) );
			return c;
		}
		c.parent = this;
		this.children.push( c );
		return c;
	}
	insertBefore( c ) { c.parent = this; this.children.unshift( c ); return c; }
	remove() { if ( this.parent ) { this.parent.children = this.parent.children.filter( ( k ) => k !== this ); } }
	setAttribute( k, v ) { this.attrs[ k ] = String( v ); }
	addEventListener( type, fn ) { ( this.listeners[ type ] = this.listeners[ type ] || [] ).push( fn ); }
	fire( type ) { ( this.listeners[ type ] || [] ).forEach( ( fn ) => fn( { preventDefault() {} } ) ); }
	focus() {}
	select() {}
	get firstChild() { return this.children[ 0 ] || null; }
	all() { return [ this ].concat( ...this.children.map( ( c ) => ( c.all ? c.all() : [] ) ) ); }
	querySelector( sel ) { return this.all().filter( ( n ) => n !== this && n.cls && n.cls.has( sel.replace( /^\./, '' ) ) )[ 0 ] || null; }
}
class Text {
	constructor( t ) { this.textContent = t; }
}
const document = {
	createElement: ( t ) => new Node( t ),
	createTextNode: ( t ) => new Text( t ),
	createDocumentFragment: () => new Node( '#frag' ),
	getElementById: () => null
};
const buttons = ( root ) => root.all().filter( ( n ) => n.tagName === 'BUTTON' || n.tagName === 'A' );
const buttonNamed = ( root, name ) => buttons( root ).filter( ( b ) => b.textContent === name )[ 0 ];
const tick = () => new Promise( ( r ) => setTimeout( r, 0 ) );

// ── fake wiki ───────────────────────────────────────────────────────────────
let talkText = '';
let saved = [];
function makeMw( user ) {
	return {
		config: { get: ( k ) => ( { wgUserName: user } )[ k ] },
		util: { getUrl: ( t ) => '/wiki/' + t },
		user: { getRights: () => Promise.resolve( [] ) },
		Api: function () {
			this.get = ( p ) => Promise.resolve( p.list === 'tags' ? { query: { tags: [] } } :
				{ query: { pages: [ { revisions: [ { timestamp: '2026-09-24T10:00:00Z', slots: { main: { content: talkText } } } ] } ] } } );
			this.postWithEditToken = ( p ) => {
				saved.push( p );
				talkText = p.text;
				return Promise.resolve( {} );
			};
		}
	};
}
const $ = { Deferred: () => ( { reject: ( c ) => ( { promise: () => Promise.reject( c ) } ) } ) };

function loadGadget( user ) {
	const src = fs.readFileSync( path.join( __dirname, '..', 'NeedsWork', 'needs-work.js' ), 'utf8' ) +
		'\n;module.exports = { noteRow: noteRow, ago: ago };';
	const m = { exports: {} };
	const req = ( id ) => ( id === './needs-work-wikitext.js' ? nw : id === './patrol-reasons.json' ? VOCAB : null );
	// Config says nobody is signed in while loading, so the start-up block stays idle.
	const mw = makeMw( user );
	const realGet = mw.config.get;
	mw.config.get = () => null;
	new Function( 'require', 'module', 'exports', 'mw', '$', 'document', src )( req, m, m.exports, mw, $, document );
	mw.config.get = realGet;
	return m.exports;
}

const SIG = '~'.repeat( 4 );
const TALK = '== Needs work (23 September 2026) ==\n\n{{Needs work\n|reason = source\n|note   = Please add a source other than DRDB.\n|user   = ExampleMaple\n|revs   = 1-2\n|by     = ExampleAdmin\n|date   = 2026-09-23\n}}\n' + SIG + '\n';
const today = new Date().toISOString().slice( 0, 10 );

let pass = 0, fail = 0;
async function t( name, fn ) {
	talkText = TALK;
	saved = [];
	try { await fn(); pass++; console.log( '  ok ' + name ); } catch ( e ) { fail++; console.log( 'FAIL ' + name + '\n  ' + e.message ); }
}

( async () => {
	await t( 'an editor says it\'s fixed: params, a signed reply, and the strip turns to Being reviewed', async () => {
		const g = loadGadget( 'ExampleMaple' );
		const row = g.noteRow( nw.parseNotes( TALK )[ 0 ], false, 'Talk:Magic Twist' );
		assert.ok( !buttonNamed( row, 'Mark done' ), 'no Mark done for an editor' );
		buttonNamed( row, 'I\'ve fixed it' ).fire( 'click' );
		const form = row.querySelector( '.nw-form' );
		assert.ok( form, 'the question opens below the note' );
		form.all().filter( ( n ) => n.tagName === 'INPUT' )[ 0 ].value = 'Added the park\'s press release.';
		form.fire( 'submit' );
		await tick(); await tick(); await tick();
		assert.strictEqual( saved.length, 1 );
		assert.strictEqual( saved[ 0 ].summary, 'Needs work: fixed, ready for review' );
		assert.ok( saved[ 0 ].text.indexOf( '|fixed  = ' + today + '\n|fixedby = ExampleMaple\n}}' ) !== -1, saved[ 0 ].text );
		assert.ok( saved[ 0 ].text.endsWith( SIG + '\n:Fixed, ready for review. Added the park\'s press release. ' + SIG ), saved[ 0 ].text );
		assert.ok( /^Being reviewed/.test( row.textContent ), row.textContent );
		assert.ok( row.textContent.indexOf( 'Fixed by you on' ) !== -1 );
		assert.ok( !buttonNamed( row, 'I\'ve fixed it' ), 'no second claim' );
	} );
	await t( 'a patroller sends it back: the params go, a reply says what\'s left', async () => {
		talkText = nw.markFixed( TALK, 0, '2026-09-24', 'ExampleMaple' );
		const g = loadGadget( 'ExampleAdmin' );
		const row = g.noteRow( nw.parseNotes( talkText )[ 0 ], true, 'Talk:Magic Twist' );
		assert.ok( /^Being reviewed/.test( row.textContent ) );
		buttonNamed( row, 'Not yet' ).fire( 'click' );
		const form = row.querySelector( '.nw-form' );
		form.all().filter( ( n ) => n.tagName === 'INPUT' )[ 0 ].value = 'The source is still DRDB.';
		form.fire( 'submit' );
		await tick(); await tick(); await tick();
		assert.strictEqual( saved[ 0 ].summary, 'Needs work: not yet' );
		assert.strictEqual( saved[ 0 ].text, TALK.replace( /\n$/, '' ) + '\n:Not fixed yet. The source is still DRDB. ' + SIG );
		assert.ok( /^Needs work/.test( row.textContent ), row.textContent );
	} );
	await t( 'a patroller marks a reviewed note done and thanks the fixer', async () => {
		talkText = nw.markFixed( TALK, 0, '2026-09-24', 'ExampleMaple' );
		const g = loadGadget( 'ExampleAdmin' );
		const row = g.noteRow( nw.parseNotes( talkText )[ 0 ], true, 'Talk:Magic Twist' );
		buttonNamed( row, 'Mark done' ).fire( 'click' );
		assert.strictEqual( saved.length, 0, 'nothing saved until the reply is seen' );
		const form = row.querySelector( '.nw-form' );
		assert.ok( form, 'the reply opens below the note' );
		assert.ok( form.textContent.indexOf( 'Reply to ExampleMaple' ) === 0, form.textContent );
		assert.ok( form.querySelector( '.nw-form__hint' ).textContent.indexOf( 'Talk:Magic Twist' ) !== -1 );
		const input = form.all().filter( ( x ) => x.tagName === 'INPUT' )[ 0 ];
		assert.strictEqual( input.value, 'Done, thanks.' );
		assert.ok( buttonNamed( form, 'Mark done and reply' ) );
		input.value = 'Thanks, the press release is a good source.';
		input.fire( 'input' );
		form.fire( 'submit' );
		await tick(); await tick(); await tick();
		const n = nw.parseNotes( saved[ 0 ].text )[ 0 ];
		assert.ok( !n.open && n.doneby === 'ExampleAdmin' );
		assert.ok( saved[ 0 ].text.endsWith( ':Thanks, the press release is a good source. ' + SIG ), saved[ 0 ].text );
		assert.ok( row.classList.contains( 'nw-note--done' ) );
		assert.ok( !row.querySelector( '.nw-form' ), 'the reply closes once saved' );
	} );
	await t( 'emptying the reply marks a reviewed note done without one', async () => {
		talkText = nw.markFixed( TALK, 0, '2026-09-24', 'ExampleMaple' );
		const g = loadGadget( 'ExampleAdmin' );
		const row = g.noteRow( nw.parseNotes( talkText )[ 0 ], true, 'Talk:Magic Twist' );
		buttonNamed( row, 'Mark done' ).fire( 'click' );
		const form = row.querySelector( '.nw-form' );
		const input = form.all().filter( ( x ) => x.tagName === 'INPUT' )[ 0 ];
		input.value = '  ';
		input.fire( 'input' );
		assert.ok( buttonNamed( form, 'Mark done' ), 'the button says no reply' );
		form.fire( 'submit' );
		await tick(); await tick(); await tick();
		assert.ok( !nw.parseNotes( saved[ 0 ].text )[ 0 ].open );
		assert.ok( !/^:/m.test( saved[ 0 ].text ), saved[ 0 ].text );
	} );
	await t( 'marking an unclaimed note done adds no reply', async () => {
		const g = loadGadget( 'ExampleAdmin' );
		const row = g.noteRow( nw.parseNotes( TALK )[ 0 ], true, 'Talk:Magic Twist' );
		assert.ok( !buttonNamed( row, 'Not yet' ) );
		buttonNamed( row, 'Mark done' ).fire( 'click' );
		await tick(); await tick(); await tick();
		assert.strictEqual( saved[ 0 ].text.indexOf( 'thanks' ), -1 );
	} );
	await t( 'someone else claimed it first: nothing is saved, and the row says so', async () => {
		const g = loadGadget( 'ExampleMaple' );
		const row = g.noteRow( nw.parseNotes( TALK )[ 0 ], false, 'Talk:Magic Twist' );
		talkText = nw.markFixed( TALK, 0, '2026-09-24', 'Someone' );
		buttonNamed( row, 'I\'ve fixed it' ).fire( 'click' );
		row.querySelector( '.nw-form' ).fire( 'submit' );
		await tick(); await tick(); await tick();
		assert.strictEqual( saved.length, 0 );
		assert.ok( row.querySelector( '.nw-form__status' ).textContent.indexOf( 'Someone got there first' ) === 0 );
	} );

	await t( 'a note dated yesterday is Yesterday this morning, not Today', async () => {
		const g = loadGadget( 'ExampleAdmin' );
		const nine = Date.parse( '2026-09-24T09:00:00Z' );
		assert.strictEqual( g.ago( '2026-09-23', nine ), 'Yesterday' );
		assert.strictEqual( g.ago( '2026-09-24', nine ), 'Today' );
		assert.strictEqual( g.ago( '2026-09-20', nine ), '4 days ago' );
		assert.strictEqual( g.ago( '2026-09-23T23:30:00Z', nine ), 'Yesterday' );
	} );

	console.log( `\n${ pass } passed, ${ fail } failed` );
	process.exit( fail ? 1 : 0 );
} )();
