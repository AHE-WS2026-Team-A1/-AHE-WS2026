% export_mem.m -- write .mem files (hex, one value per line) for the Verilog design
load('mlp_int8.mat');                  % W1q b1q W2q b2q sh1
load('mnist14.mat');                   % Xte Yte (uint8)
outdir = '../hdl/mem';
if ~isfolder(outdir), mkdir(outdir); end

nImg = 500;                            % fixed test set: first 500 test images
Xq   = round(double(Xte(1:nImg,:))/255*127);     % 500 x 196, values 0..127
lab  = double(Yte(1:nImg));

% --- golden results of the integer model ----------------------------------
acc1 = W1q*Xq' + b1q;                  % 32 x 500
a1   = min(127, floor((max(acc1,0) + 2^(sh1-1)) / 2^sh1));
acc2 = W2q*a1 + b2q;                   % 10 x 500
[~,p] = max(acc2,[],1);  pred = p(:)-1;                 % digits 0..9
fprintf('int8 accuracy on these %d images: %.2f %%\n', nImg, 100*mean(pred==lab));

% --- ABFT checksum rows (column sums of the weights) ----------------------
c1  = sum(W1q,1);   s1 = sum(b1q);     % layer 1: sum(acc1) = c1*x + s1
c2  = sum(W2q,1);   s2 = sum(b2q);     % layer 2: sum(acc2) = c2*a1 + s2
assert(all(sum(acc1,1) == c1*Xq' + s1));       % self-check of the identity
assert(all(sum(acc2,1) == c2*a1  + s2));

% --- write files ----------------------------------------------------------
wr = @(name,vals,bits) writeHex(fullfile(outdir,name), vals, bits);
wr('w1.mem',      W1q',  8);           % neuron by neuron, 196 weights each
wr('b1.mem',      b1q,  32);
wr('w2.mem',      W2q',  8);           % neuron by neuron, 32 weights each
wr('b2.mem',      b2q,  32);
wr('c1.mem',      c1,   32);           % ABFT checksum row, layer 1 (196 values)
wr('c2.mem',      c2,   32);           % ABFT checksum row, layer 2 (32 values)
wr('sums.mem',    [s1; s2], 32);       % ABFT bias sums
wr('images.mem',  Xq',   8);           % image by image, 196 bytes each
wr('labels.mem',  lab,   8);
wr('golden_pred.mem',   pred,   8);    % expected digit per image
wr('golden_scores.mem', acc2,  32);    % expected 10 scores per image (image by image)
fprintf('shift sh1 = %d\n', sh1);
disp(['written to ' outdir]);

function writeHex(fname, vals, nbits)
    v = double(vals(:));
    v(v<0) = v(v<0) + 2^nbits;                       % two's complement
    fid = fopen(fname,'w');
    fprintf(fid, ['%0' num2str(nbits/4) 'X\n'], v);
    fclose(fid);
end