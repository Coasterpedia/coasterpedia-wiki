<template>
	<span class="iw-licprev">
		<button
			type="button"
			class="iw-linkbtn iw-licprev__btn"
			:disabled="!( wikitext && wikitext.trim() )"
			@click="open"
		>{{ label }}</button>

		<cdx-dialog
			v-model:open="isOpen"
			title="Licence preview"
			:subtitle="wikitext"
			:use-close-button="true"
			:primary-action="primaryAction"
			@primary="isOpen = false"
		>
			<div v-if="loading" class="iw-licprev__loading">
				<cdx-progress-bar :aria-label="'Rendering preview'" inline></cdx-progress-bar>
			</div>
			<cdx-message v-else-if="error" type="error" inline>
				Couldn't show this licence template. Check it's a valid template, such as <code>{{ egTemplate }}</code>.
			</cdx-message>
			<!-- The HTML is the wiki's own parse of a licence card; trusted. -->
			<!-- eslint-disable-next-line vue/no-v-html -->
			<div v-else class="iw-licprev__render mw-parser-output" v-html="html"></div>
		</cdx-dialog>
	</span>
</template>

<script>
// A "Preview" button that renders a licence/source notice card in a Codex dialog
// — the button-triggered preview MediaWiki's UploadWizard uses for a custom
// licence, NOT a live keystroke render. Given the card wikitext (e.g.
// "{{CC-BY-SA|type=4.0}}" or a hand-typed "{{Cc-by-2.0}}"), it parses on open
// (api.renderWikitext caches by string) and shows the result. CdxDialog owns the
// backdrop / focus / teleport so this works reliably inside the mounted gadget.
const { defineComponent, ref } = require( 'vue' );
const { CdxDialog, CdxProgressBar, CdxMessage } = require( '@wikimedia/codex' );
const api = require( './image-wizard-api.js' );

module.exports = exports = defineComponent( {
	name: 'ImageWizardLicencePreview',
	components: { CdxDialog, CdxProgressBar, CdxMessage },

	props: {
		wikitext: { type: String, default: '' },
		label:    { type: String, default: 'Preview' }
	},

	setup( props ) {
		const isOpen  = ref( false );
		const loading = ref( false );
		const error   = ref( false );
		const html    = ref( '' );
		const primaryAction = { label: 'Dismiss', actionType: 'progressive' };

		function open() {
			const tpl = ( props.wikitext || '' ).trim();
			if ( !tpl ) { return; }
			isOpen.value = true;
			loading.value = true;
			error.value = false;
			html.value = '';
			api.renderWikitext( tpl )
				.then( function ( out ) { html.value = out; } )
				.catch( function () { error.value = true; } )
				.then( function () { loading.value = false; } );
		}

		return { isOpen, loading, error, html, primaryAction, open, egTemplate: '{{Cc-by-2.0}}' };
	}
} );
</script>
