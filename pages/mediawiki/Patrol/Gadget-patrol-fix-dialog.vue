<template>
	<cdx-dialog
		class="pt-fix"
		:open="isOpen"
		:title="'Tell ' + ( info ? info.user : '' ) + ' what changed'"
		:subtitle="info ? info.page : ''"
		close-button-label="Close"
		:use-close-button="true"
		:primary-action="primaryAction"
		:default-action="{ label: 'Not this time', disabled: busy }"
		@primary="send"
		@default="isOpen = false"
		@update:open="isOpen = $event"
	>
		<template v-if="info">
			<p class="pt-hint">Your edit came after {{ info.user }}'s and changed what they wrote. The diff behind this dialog is what they'll be pointed to.</p>
			<fieldset class="pt-fieldset">
				<legend class="pt-legend">What did you fix?</legend>
				<div class="pt-pills">
					<button
						v-for="r in REASONS"
						:key="r.key"
						type="button"
						class="pt-pill"
						:aria-pressed="reasons.indexOf( r.key ) !== -1 ? 'true' : 'false'"
						@click="toggle( r.key )"
					>{{ r.label }}</button>
				</div>
			</fieldset>
			<cdx-field class="pt-field">
				<template #label>What you changed (optional)</template>
				<cdx-text-input v-model="note" placeholder="e.g. moved New York from country to state"></cdx-text-input>
			</cdx-field>
			<patrol-composer
				v-if="editor"
				v-model:text="msgText"
				:optional="false"
				:user="info.user"
				:page="info.page"
				kind="fix"
				:reasons="reasons"
				:why="otherOnly ? note : ''"
				:note="otherOnly ? '' : note"
				:history="editor.history"
			></patrol-composer>
			<cdx-message v-if="error" type="error">{{ error }}</cdx-message>
		</template>
	</cdx-dialog>
</template>

<script>
// Reached from the diff of your own edit when it follows someone else's: the
// case the patrol log never shows, where a patroller fixes an edit forward and
// its author never hears about it.
const { defineComponent } = require( 'vue' );
const { CdxDialog, CdxField, CdxTextInput, CdxMessage } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );
const PatrolComposer = require( './patrol-composer.vue' );

module.exports = exports = defineComponent( {
	name: 'PatrolFixDialog',
	components: { CdxDialog, CdxField, CdxTextInput, CdxMessage, PatrolComposer },
	data: function () {
		return {
			REASONS: core.VOCAB.reasons,
			isOpen: false, info: null, editor: null,
			reasons: [], note: '', msgText: '', busy: false, error: ''
		};
	},
	computed: {
		// "Other" alone: the note is what was corrected, so it stands in for the reason's phrase.
		otherOnly: function () {
			return this.reasons.length === 1 && this.reasons[ 0 ] === 'other';
		},
		primaryAction: function () {
			return {
				label: this.busy ? 'Sending…' : 'Send',
				actionType: 'progressive',
				disabled: this.busy || !this.reasons.length || !this.msgText.trim()
			};
		}
	},
	methods: {
		open: function ( info ) {
			const self = this;
			this.info = info;
			this.reasons = [];
			this.note = '';
			this.msgText = '';
			this.error = '';
			this.editor = null;
			this.isOpen = true;
			api.editorInfo( info.user ).then( function ( e ) { self.editor = e; } );
		},
		toggle: function ( k ) {
			const i = this.reasons.indexOf( k );
			if ( i === -1 ) {
				this.reasons.push( k );
			} else {
				this.reasons.splice( i, 1 );
			}
		},
		send: function () {
			const self = this;
			const info = this.info;
			const diff = '[[Special:Diff/' + info.oldid + '/' + info.newid + '|the change]]';
			const text = this.msgText.indexOf( 'Special:Diff/' ) === -1 ? this.msgText.replace( /\s*$/, '' ) + ' Here is ' + diff + '.' : this.msgText;
			this.busy = true;
			this.error = '';
			api.sendMessage( info.user, {
				text: text,
				labels: this.reasons.map( core.reasonLabel ),
				page: info.page,
				heading: 'Your edit to ' + info.page
			} ).then( function () {
				self.isOpen = false;
				mw.notify( 'Message sent to ' + info.user + '.' );
			}, function ( e ) {
				self.error = e.message;
			} ).then( function () { self.busy = false; } );
		}
	}
} );
</script>
