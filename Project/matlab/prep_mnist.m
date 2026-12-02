% prep_mnist.m  -- download MNIST, shrink 28x28 to 14x14, save as .mat
base  = 'https://ossci-datasets.s3.amazonaws.com/mnist/';
names = {'train-images-idx3-ubyte','train-labels-idx1-ubyte', ...
         't10k-images-idx3-ubyte','t10k-labels-idx1-ubyte'};
if ~isfolder('data'), mkdir('data'); end
for i = 1:numel(names)
    if ~isfile(fullfile('data', names{i}))
        gunzip(websave(fullfile('data', [names{i} '.gz']), [base names{i} '.gz']), 'data');
    end
end

Xtr = shrink(readImages('data/train-images-idx3-ubyte'));
Ytr = readLabels('data/train-labels-idx1-ubyte');
Xte = shrink(readImages('data/t10k-images-idx3-ubyte'));
Yte = readLabels('data/t10k-labels-idx1-ubyte');

save('mnist14.mat', 'Xtr', 'Ytr', 'Xte', 'Yte');
fprintf('train: %d x %d, test: %d x %d\n', size(Xtr), size(Xte));

imagesc(reshape(Xte(1,:), 14, 14)'); colormap gray; axis image;
title(sprintf('first test image, label %d', Yte(1)));
if ~isfolder('../docs/figures'), mkdir('../docs/figures'); end
exportgraphics(gcf, '../docs/figures/mnist_14x14_example.png', 'Resolution', 200, 'BackgroundColor', 'white');

function X = readImages(f)
    fid = fopen(f, 'r', 'b');
    fread(fid, 1, 'int32'); n = fread(fid, 1, 'int32');
    r = fread(fid, 1, 'int32'); c = fread(fid, 1, 'int32');
    X = fread(fid, n*r*c, 'uint8=>uint8'); fclose(fid);
    X = permute(reshape(X, [c r n]), [2 1 3]);   % rows x cols x n
end

function y = readLabels(f)
    fid = fopen(f, 'r', 'b'); fread(fid, 2, 'int32');
    y = fread(fid, Inf, 'uint8=>uint8'); fclose(fid);
end

function X = shrink(I)            % 2x2 average, then flatten row by row
    I = double(I);
    S = (I(1:2:end,1:2:end,:) + I(2:2:end,1:2:end,:) + ...
         I(1:2:end,2:2:end,:) + I(2:2:end,2:2:end,:)) / 4;
    X = uint8(round(S));          % 14 x 14 x n
    X = reshape(permute(X, [2 1 3]), 196, [])';   % n x 196
end