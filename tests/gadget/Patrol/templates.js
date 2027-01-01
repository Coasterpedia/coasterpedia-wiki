// Copied from ImageWizard-harness/tests/templates.js, pointed at Gadgets/Patrol.
// Compiles every .vue file's TEMPLATE.
//
// tests/components.js drives setup() and so only ever compiles the <script>
// block — which is why a broken template shipped: `{{ '{{' + lang + '}}' }}`
// closes its own interpolation early, and the gadget died on load with
// "SyntaxError: Unexpected token '}'" while all 250 assertions stayed green.
//
// This is deliberately not a rendering test. It asks the one question the other
// suites cannot: would ResourceLoader be able to parse this file at all.
const fs = require( 'fs' );
const path = require( 'path' );
const { parse, compileTemplate } = require( path.join( __dirname, '..', 'ImageWizard-harness', 'node_modules', '@vue/compiler-sfc' ) );

const DIR = path.join( __dirname, '..', 'Patrol' );

let pass = 0, fail = 0;
console.log( '== every .vue template compiles' );

fs.readdirSync( DIR )
	.filter( function ( f ) { return /\.vue$/.test( f ); } )
	.sort()
	.forEach( function ( file ) {
		const source = fs.readFileSync( path.join( DIR, file ), 'utf8' );
		let errors = [];
		try {
			const parsed = parse( source, { filename: file } );
			errors = ( parsed.errors || [] ).map( String );
			const template = parsed.descriptor && parsed.descriptor.template;
			if ( !template ) {
				errors.push( 'no <template> block' );
			} else {
				const compiled = compileTemplate( {
					source: template.content,
					filename: file,
					id: file
				} );
				errors = errors.concat( ( compiled.errors || [] ).map( String ) );
			}
		} catch ( e ) {
			errors.push( e.message );
		}
		if ( errors.length ) {
			fail++;
			console.log( '  FAIL: ' + file + '\n    ' + errors.join( '\n    ' ) );
		} else {
			pass++;
		}
	} );

console.log( `\n${ pass } passed, ${ fail } failed` );
process.exit( fail ? 1 : 0 );
